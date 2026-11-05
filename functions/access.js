'use strict';
function promotionScope(config, now = Date.now()) {
  if (!config || config.enabled !== true) throw new Error('Promotion is not available.');
  if (config.kind === 'free-pro') {
    if (config.lifetime === true && config.clientApproved === true) return {active: true, lifetime: true};
    if (Number.isInteger(config.durationDays) && config.durationDays > 0 && config.clientApproved === true) {
      return {active: true, lifetime: false, expiresAt: now + config.durationDays * 86400000};
    }
    throw new Error('Promotion terms require client confirmation.');
  }
  // Billing offers grant nothing until a store-verified transaction arrives.
  throw new Error('Discount checkout requires configured store billing.');
}
module.exports = {promotionScope};
