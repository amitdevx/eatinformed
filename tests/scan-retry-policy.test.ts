import test from 'node:test';
import assert from 'node:assert/strict';
import { scanRetryPolicy } from '../src/lib/scan-retry-policy';

test('completed provider failures require deliberate new attempt, uncertain failures preserve key', () => {
  assert.equal(scanRetryPolicy(502, { operationState: 'complete' }), 'new-attempt');
  assert.equal(scanRetryPolicy(504, { operationState: 'complete' }), 'new-attempt');
  assert.equal(scanRetryPolicy(502, {}), 'same-attempt');
  assert.equal(scanRetryPolicy(409, { code: 'scan_in_progress' }), 'same-attempt');
  assert.equal(scanRetryPolicy(429, {}), 'same-attempt');
  assert.equal(scanRetryPolicy(401, {}), 'same-attempt');
  assert.equal(scanRetryPolicy(422, {}), 'new-attempt');
});
