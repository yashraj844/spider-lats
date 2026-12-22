const test = require('node:test');
const assert = require('node:assert');
const { nextStatus, estimateEta } = require('../src/process');

test('nextStatus moves an order forward', () => {
  assert.strictEqual(nextStatus('placed'), 'preparing');
  assert.strictEqual(nextStatus('out_for_delivery'), 'delivered');
});

test('nextStatus stays on delivered', () => {
  assert.strictEqual(nextStatus('delivered'), 'delivered');
});

test('nextStatus throws on a bad status', () => {
  assert.throws(() => nextStatus('lost'));
});

test('a 2 km trip takes 14 to 17 minutes including traffic', (t) => {
  t.mock.method(Math, 'random', () => 0);
  assert.strictEqual(estimateEta(2), 14);

  Math.random.mock.mockImplementation(() => 0.99);
  assert.strictEqual(estimateEta(2), 17);
});
