import test from 'node:test';
import assert from 'node:assert/strict';

import { quotaMessage } from '../src/lib/quota-message';

test('quota message shows the server reset time when available', () => {
  const message = quotaMessage({ error: 'Allowance reached.', customerQuota: { nextAvailableAt: 1_800_000_000_000 } }, 'en-US');
  assert.equal(message, `Allowance reached. Next scan available at ${new Date(1_800_000_000_000).toLocaleTimeString('en-US')}.`);
});

test('quota message falls back to server retry seconds for attempt throttles', () => {
  assert.equal(quotaMessage({ error: 'Slow down.', retryAfterSeconds: 61 }), 'Slow down. Try again in 2 min.');
});

test('quota message never invents a reset time when server metadata is absent', () => {
  assert.equal(quotaMessage({}), 'Your scan allowance is exhausted.');
});
