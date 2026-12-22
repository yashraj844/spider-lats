const test = require('node:test');
const assert = require('node:assert/strict');
const health = require('../src/health');

const ok = async () => 'PONG';
const fail = async () => { throw Error('private error'); };
for (const [name, query, ping, ready, code] of [
  ['healthy', ok, ok, true, 200],
  ['postgres down', fail, ok, true, 503],
  ['redis down', ok, fail, true, 503],
  ['redis reconnecting', ok, ok, false, 503],
  ['invalid pong', ok, async () => 'ERR', true, 503],
  ['timeout', () => new Promise(() => {}), ok, true, 503],
]) {
  test(name, async () => {
    const res = {
      set() {},
      status(n) { this.code = n; return this; },
      json(body) { this.body = body; },
    };
    await health({ query }, { ping, isReady: ready }, 20)(null, res);
    assert.equal(res.code, code);
    assert.deepEqual(res.body, { status: code === 200 ? 'ok' : 'unhealthy' });
  });
}
