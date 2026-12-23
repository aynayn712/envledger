import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';

const cli = '_build/js/release/build/cmd/envledger/envledger.js';
const contract = 'examples/contract.json';

function run(...args) {
  const result = spawnSync(process.execPath, [cli, ...args], { encoding: 'utf8' });
  assert.ifError(result.error);
  return result;
}

test('valid staging configuration returns success', () => {
  const result = run('--json', 'check', contract, 'examples/staging.env.sample');
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), []);
});

test('invalid configuration returns structured findings without values', () => {
  const input = run('--json', 'check', contract, 'examples/broken.env.sample');
  assert.equal(input.status, 1, input.stderr);
  assert.deepEqual(JSON.parse(input.stdout).map(item => item.code), [
    'duplicate_key', 'invalid_value', 'missing_required', 'invalid_value', 'unknown_key',
  ]);
  assert.doesNotMatch(input.stdout, /70000|8080|qa/);
});

test('comparison identifies three incompatible changes', () => {
  const result = run('--json', 'diff', contract, 'examples/next-contract.json');
  assert.equal(result.status, 1, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout).map(item => item.code), [
    'removed_choice', 'narrowed_range', 'new_required',
  ]);
});

test('rollout produces a fixture validated by both versions or reports a blocker', () => {
  const next = 'examples/transition-contract.json';
  const result = run('fixture', contract, next);
  assert.equal(result.status, 0, result.stderr);
  const directory = mkdtempSync(join(tmpdir(), 'envledger-fixture-'));
  try {
    const file = join(directory, 'shared.env');
    writeFileSync(file, result.stdout);
    for (const version of [contract, next]) {
      assert.equal(run('check', version, file).status, 0);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
  const blocked = run('--json', 'rollout', contract, 'examples/next-contract.json');
  assert.equal(blocked.status, 1, blocked.stderr);
  assert.deepEqual(JSON.parse(blocked.stdout).map(item => item.code), ['required_by_new_only']);
});

test('reports an irreducible fleet conflict even though each pair is compatible', () => {
  const a = 'examples/fleet/a.json';
  const b = 'examples/fleet/b.json';
  const c = 'examples/fleet/c.json';
  const observer = 'examples/fleet/observer.json';
  for (const pair of [[a, b], [b, c], [c, a]]) {
    assert.equal(run('rollout', ...pair).status, 0);
  }
  const blocked = run('--json', 'rollout', a, b, c, observer);
  assert.equal(blocked.status, 1, blocked.stderr);
  assert.deepEqual(JSON.parse(blocked.stdout).map(({ code, key, message }) => [code, key, message]), [
    ['disjoint_rules', 'JOB_EVENT_FORMAT', 'No value satisfies versions 1, 2, 3'],
  ]);
  const impossible = run('fixture', a, b, c);
  assert.equal(impossible.status, 1);
  assert.equal(impossible.stdout, '');
  const shared = run('fixture', a, b, observer);
  assert.equal(shared.status, 0, shared.stderr);
  assert.equal(shared.stdout, 'JOB_EVENT_FORMAT="msgpack"\n');
});

test('bad flags and unreadable or malformed input return exit code 2', () => {
  const directory = mkdtempSync(join(tmpdir(), 'envledger-test-'));
  try {
    const missing = join(directory, 'missing.env');
    const invalid = join(directory, 'invalid.env');
    const badContract = join(directory, 'invalid.json');
    writeFileSync(invalid, Buffer.from([0xff]));
    writeFileSync(badContract, '{"secret-value-in-invalid-json"');
    for (const result of [
      run('bogus', 'x', 'y'),
      run('rollout', contract),
      run('rollout', contract, contract, badContract),
      run('check', contract, missing),
      run('check', contract, invalid),
      run('check', badContract, 'examples/staging.env.sample'),
    ]) {
      assert.equal(result.status, 2);
      assert.equal(result.stdout, '');
      assert.notEqual(result.stderr, '');
      assert.doesNotMatch(result.stderr, /secret-value-in-invalid-json/);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});
