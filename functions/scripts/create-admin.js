'use strict';

const readline = require('node:readline');
const {applicationDefault, initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {FieldValue, getFirestore} = require('firebase-admin/firestore');

const projectId = process.env.GCLOUD_PROJECT || process.env.GOOGLE_CLOUD_PROJECT || 'best-u-29f84';
const app = initializeApp({credential: applicationDefault(), projectId});

function ask(question) {
  const terminal = readline.createInterface({input: process.stdin, output: process.stdout});
  return new Promise(resolve => terminal.question(question, answer => {
    terminal.close();
    resolve(answer.trim());
  }));
}

function askHidden(question) {
  if (!process.stdin.isTTY || typeof process.stdin.setRawMode !== 'function') {
    throw new Error('Run this command in an interactive terminal so the password can stay hidden.');
  }

  return new Promise((resolve, reject) => {
    process.stdout.write(question);
    process.stdin.setRawMode(true);
    process.stdin.resume();
    let password = '';
    const restoreTerminal = () => {
      process.stdin.removeListener('data', onData);
      process.stdin.setRawMode(false);
      process.stdout.write('\n');
    };
    const onData = chunk => {
      for (const character of chunk.toString()) {
        if (character === '\u0003') {
          restoreTerminal();
          reject(new Error('Account setup cancelled.'));
          return;
        }
        if (character === '\r' || character === '\n') {
          restoreTerminal();
          resolve(password);
          return;
        }
        if (character === '\u007f' || character === '\b') {
          password = password.slice(0, -1);
        } else {
          password += character;
        }
      }
    };
    process.stdin.on('data', onData);
  });
}

async function main() {
  const email = (await ask('Admin email: ')).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new Error('Enter a valid email address.');
  }

  const auth = getAuth();
  let account;
  let isNewAccount = false;
  try {
    account = await auth.getUserByEmail(email);
    console.log('Existing account found; its password will not be changed.');
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
    const password = await askHidden('New account password (12+ characters): ');
    if (password.length < 12) {
      throw new Error('Use a password with at least 12 characters. No account was created.');
    }
    account = await auth.createUser({email, password, displayName: 'Best-U Admin'});
    isNewAccount = true;
  }

  await auth.setCustomUserClaims(account.uid, {
    ...account.customClaims,
    admin: true,
  });

  const profile = {
    email,
    role: 'admin',
    isAdmin: true,
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (isNewAccount) {
    profile.name = 'Best-U Admin';
    profile.createdAt = FieldValue.serverTimestamp();
  }
  await getFirestore().doc(`users/${account.uid}`).set(profile, {merge: true});

  console.log(`Admin account is ready: ${email}`);
  console.log('The password was not printed or saved by this script.');
  console.log('Sign in to the Admin Panel with this email and password, then refresh the page.');
}

main().catch(error => {
  if (error.code === 'app/invalid-credential' || /default credentials/i.test(error.message)) {
    console.error('Google credentials are missing. Run `gcloud auth application-default login` with a project admin account, then run `npm run create-admin` again.');
  } else {
    console.error(error.message || 'Admin account setup failed.');
  }
  process.exitCode = 1;
}).finally(() => app.delete());
