import assert from 'node:assert';
import { feeBreakdown, preview } from '../api/server.js';
// Base tax 1% total = creator 0.7%, Croza 0.3%; additional creator tax sits on top.
let base = feeBreakdown(0);
assert.equal(base.baseFeePercent, 1); assert.equal(base.baseCreatorPercent, 0.7); assert.equal(base.baseCrozaPercent, 0.3);
assert.equal(base.traderPaysPercent, 1); assert.equal(base.creatorPercent, 0.7); assert.equal(base.crozaPercent, 0.3);
// Additional tax 2% -> trader 3%, creator 2.7%, Croza still 0.3%
let f = feeBreakdown(200);
assert.equal(f.traderPaysPercent, 3); assert.equal(f.creatorPercent, 2.7); assert.equal(f.crozaPercent, 0.3);
assert.equal(f.poolFeePips, 30000); assert.equal(f.exampleVolumeUsd10000.creatorUsd, 270);
f = feeBreakdown(0);
assert.equal(f.traderPaysPercent, 1); assert.equal(f.creatorPercent, 0.7);
f = feeBreakdown(1000);
assert.equal(f.traderPaysPercent, 11); assert.equal(f.creatorPercent, 10.7);
const p = await preview({ name: 'Test', symbol: 'TEST', creator: '0x000000000000000000000000000000000000dEaD' });
assert.equal(p.chainId, 196); assert.equal(p.status, 'factory_not_deployed'); assert.equal(p.additionalTaxBps, 0); assert.equal(p.fees.traderPaysPercent, 1); assert.equal(p.fees.creatorPercent, 0.7); assert.equal(p.fees.crozaPercent, 0.3);
await assert.rejects(() => preview({ name: 'X', symbol: 'X', additionalTaxBps: 1001, creator: '0x000000000000000000000000000000000000dEaD' }));
console.log('fee-math tests OK');
