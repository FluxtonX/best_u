'use strict';
const {onCall, HttpsError} = require('firebase-functions/v2/https');
const {initializeApp} = require('firebase-admin/app');
const {getFirestore, FieldValue, Timestamp} = require('firebase-admin/firestore');
const {promotionScope} = require('./access');
initializeApp();
const db = getFirestore();
function user(request) {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in.');
  return request.auth.uid;
}
exports.redeemPromotion = onCall(async request => {
  const uid = user(request);
  const code = String(request.data?.code ?? '').trim().toLowerCase();
  if (!['god', 'coolhand', 'godbless', 'church'].includes(code)) {
    throw new HttpsError('invalid-argument', 'Unknown promotion.');
  }
  return db.runTransaction(async transaction => {
    const configRef = db.doc(`promotionConfigs/${code}`);
    const redemptionRef = db.doc(`users/${uid}/redemptions/${code}`);
    const [config, redemption] = await Promise.all([transaction.get(configRef), transaction.get(redemptionRef)]);
    if (redemption.exists) return {redeemed: true, alreadyRedeemed: true};
    let scope;
    try {
      // GOD is a 50% weekly price promotion. It does not grant Pro access by
      // itself; payment still activates the paid entitlement. COOLHAND is the
      // approved free-access keyword. Keep both decisions server-side.
      if (code === 'god') {
        scope = {active: false, lifetime: false, weeklyPrice: 5,
          discountPercent: 50};
      } else if (code === 'coolhand' || code === 'godbless') {
        scope = {active: true, lifetime: true};
      } else {
        scope = promotionScope(config.data());
      }
    }
    catch (error) { throw new HttpsError('failed-precondition', error.message); }
    const entitlementRef = db.doc(`users/${uid}/entitlements/pro`);
    const existing = await transaction.get(entitlementRef);
    const old = existing.data();
    // Never shorten or replace existing paid/lifetime access.
    if (!old?.lifetime &&
        (scope.weeklyPrice != null || !old?.expiresAt || scope.lifetime ||
          (scope.expiresAt != null &&
            scope.expiresAt > old.expiresAt.toMillis()))) {
      transaction.set(entitlementRef, {...scope,
        ...(scope.expiresAt ? {expiresAt: Timestamp.fromMillis(scope.expiresAt)} : {}),
        source: 'promotion', code, updatedAt: FieldValue.serverTimestamp()});
    }
    transaction.create(redemptionRef, {code, redeemedAt: FieldValue.serverTimestamp(), scope});
    return {redeemed: true};
  });
});
