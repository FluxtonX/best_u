const {test} = require('node:test');
const assert = require('node:assert/strict');
const {promotionScope} = require('../access');
test('promotions require enabled and confirmed scope', () => {
  assert.throws(() => promotionScope(null));
  assert.throws(() => promotionScope({enabled:true,kind:'free-pro',lifetime:true}));
  assert.equal(promotionScope({enabled:true,kind:'free-pro',lifetime:true,clientApproved:true}).lifetime, true);
  assert.equal(promotionScope({enabled:true,kind:'free-pro',durationDays:7,clientApproved:true}, 0).expiresAt, 604800000);
  assert.throws(() => promotionScope({enabled:true,kind:'discount'}));
});
