// Run with trusted Application Default Credentials after confirming the account.
// Usage: npm run set-role -- <uid-or-email> <admin|coach>
const {applicationDefault, initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const [accountId, role] = process.argv.slice(2);
if (!accountId || !['admin', 'coach'].includes(role)) {
  throw new Error('Specify a confirmed UID or email and either admin or coach.');
}
function resolveCredential() {
  const adcPath = process.env.GOOGLE_APPLICATION_CREDENTIALS ||
    path.join(os.homedir(), '.config', 'gcloud', 'application_default_credentials.json');
  if (fs.existsSync(adcPath)) {
    try {
      return applicationDefault();
    } catch (_) {}
  }

  const configPath = path.join(os.homedir(), '.config', 'configstore', 'firebase-tools.json');
  if (fs.existsSync(configPath)) {
    try {
      let config = JSON.parse(fs.readFileSync(configPath, 'utf8'));
      if (config.tokens && config.tokens.access_token) {
        return {
          getAccessToken: async () => {
            if (!config.tokens.expires_at || config.tokens.expires_at <= Date.now() + 60000) {
              try {
                cp.execSync('npx --yes firebase-tools projects:list', { stdio: 'ignore' });
                config = JSON.parse(fs.readFileSync(configPath, 'utf8'));
              } catch (_) {}
            }
            return {
              access_token: config.tokens.access_token,
              expires_in: Math.max(60, Math.floor(((config.tokens.expires_at || Date.now() + 3600000) - Date.now()) / 1000)),
            };
          },
        };
      }
    } catch (_) {}
  }

  return applicationDefault();
}

const fs = require('fs');
const os = require('os');
const path = require('path');
const cp = require('child_process');

initializeApp({
  credential: resolveCredential(),
  projectId: process.env.GCLOUD_PROJECT || process.env.GOOGLE_CLOUD_PROJECT || 'best-u-29f84',
});
(async () => {
  const auth = getAuth();
  const account = accountId.includes('@')
    ? await auth.getUserByEmail(accountId)
    : await auth.getUser(accountId);
  await auth.setCustomUserClaims(account.uid, {
    ...account.customClaims,
    [role]: true,
  });
  console.log(`Granted ${role} access to ${account.email || account.uid}.`);
  console.log('Have this account sign out and back in to refresh its Firebase token.');
})().catch((error) => {
  if (error.code === 'app/invalid-credential' || /default credentials/i.test(error.message)) {
    console.error(
      'No Google Application Default Credentials were found. Run `gcloud auth application-default login` with a Google account that has Firebase Authentication Admin access, then rerun this command.',
    );
  } else {
    console.error('Could not assign role:', error.message);
  }
  process.exitCode = 1;
});
