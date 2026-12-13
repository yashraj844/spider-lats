const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const frontendDir = path.join(__dirname, '..');
const distDir = path.join(frontendDir, 'dist');

test('build.js generates dist/index.html and dist/app.js', () => {
  execFileSync(process.execPath, [path.join(frontendDir, 'build.js')], {
    cwd: frontendDir,
  });
  assert.ok(fs.existsSync(path.join(distDir, 'index.html')));
  assert.ok(fs.existsSync(path.join(distDir, 'app.js')));
});

test('built app.js uses relative /api endpoint instead of localhost', () => {
  const appJs = fs.readFileSync(path.join(distDir, 'app.js'), 'utf8');
  assert.ok(appJs.includes("'/api'"));
  assert.ok(!appJs.includes('localhost:3000'));
});
