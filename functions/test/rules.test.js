const {test, before, after} = require('node:test');
const fs = require('node:fs');
const {initializeTestEnvironment, assertFails, assertSucceeds} = require('@firebase/rules-unit-testing');
const {doc, setDoc, getDoc, updateDoc} = require('firebase/firestore');
let env;
before(async () => {
  env = await initializeTestEnvironment({projectId:'demo-best-u',
    firestore:{rules:fs.readFileSync('../firestore.rules','utf8')}});
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    await setDoc(doc(db,'users/alice'), {name:'Alice',verificationStatus:'verified'});
    await setDoc(doc(db,'users/bob'), {name:'Bob',verificationStatus:'none'});
  });
});
after(async () => { await env?.cleanup(); });
test('users cannot read each other or self-grant Pro', async () => {
  const db = env.authenticatedContext('bob').firestore();
  await assertFails(getDoc(doc(db,'users/alice')));
  await assertFails(updateDoc(doc(db,'users/bob'), {verificationStatus:'verified'}));
  await assertFails(setDoc(doc(db,'users/bob/entitlements/pro'), {active:true,lifetime:true}));
  await assertFails(setDoc(doc(db,'users/bob/redemptions/godbless'), {redeemed:true}));
  await assertSucceeds(updateDoc(doc(db,'users/bob'), {name:'New name'}));
});
test('owner nutrition history works and administrator verification works', async () => {
  await assertSucceeds(setDoc(doc(env.authenticatedContext('bob').firestore(),
    'users/bob/nutrition/meta/dailyCheckIns/2026-10-08'), {answers:{'0':false}}));
  await assertSucceeds(updateDoc(doc(env.authenticatedContext('admin',{admin:true}).firestore(),
    'users/bob'), {verificationStatus:'pending'}));
});
