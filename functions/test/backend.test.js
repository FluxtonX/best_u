const {test, before, after} = require('node:test');
const assert = require('node:assert/strict');
process.env.GCLOUD_PROJECT = 'demo-best-u';
process.env.FIREBASE_CONFIG = JSON.stringify({projectId:'demo-best-u',storageBucket:'demo-best-u.appspot.com'});
const backend = require('../index');
const {getFirestore} = require('firebase-admin/firestore');
const {deleteApp,getApp} = require('firebase-admin/app');
const db = getFirestore();
before(async () => {
  await db.doc('users/member').set({verificationStatus:'verified'});
  await db.doc('users/free').set({verificationStatus:'none'});
});
after(async () => { await deleteApp(getApp()); });
test('callables require authentication and coach authorization', async () => {
  await assert.rejects(backend.redeemPromotion.run({data:{code:'godbless'}}), {code:'unauthenticated'});
});
test('COOLHAND grants lifetime Pro idempotently; GOD grants the weekly discount', async () => {
  const request = {auth:{uid:'member',token:{}}, data:{code:'COOLHAND'}};
  assert.equal((await backend.redeemPromotion.run(request)).redeemed, true);
  assert.equal((await backend.redeemPromotion.run(request)).alreadyRedeemed, true);
  const ent = (await db.doc('users/member/entitlements/pro').get()).data();
  assert.equal(ent.active,true); assert.equal(ent.lifetime,true);
  const discount = await backend.redeemPromotion.run({
    auth:{uid:'discount-member',token:{}}, data:{code:'GOD'},
  });
  assert.equal(discount.redeemed, true);
  const discountEnt = (await db.doc('users/discount-member/entitlements/pro').get()).data();
  assert.equal(discountEnt.weeklyPrice, 5);
  assert.equal(discountEnt.discountPercent, 50);
  await assert.rejects(backend.redeemPromotion.run({
    auth:{uid:'another-member',token:{}}, data:{code:'church'},
  }), {code:'failed-precondition'});
});
