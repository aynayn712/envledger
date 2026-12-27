// Run from a checkout or the unpacked Mooncakes archive with Node.js 22+.
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const cwd = fileURLToPath(new URL('../', import.meta.url));
const cli = '_build/js/release/build/cmd/envledger/envledger.js';
const fleet = ['a', 'b', 'c'].map(id => `examples/fleet/${id}.json`);

function run(expected, ...args) {
  const result = spawnSync(process.execPath, [cli, ...args], { cwd, encoding: 'utf8' });
  assert.ifError(result.error);
  assert.equal(result.status, expected, `${args.join(' ')}: ${result.stderr || result.stdout}`);
  return result.stdout;
}

execFileSync('moon', ['build', '--target', 'js', '--release'], { cwd, stdio: 'inherit' });

for (const [i, j] of [[0, 1], [1, 2], [0, 2]]) {
  const sample = run(0, 'fixture', fleet[i], fleet[j]);
  console.log(`${'ABC'[i]} + ${'ABC'[j]}: ${sample.trim()}`);
}

const conflicts = JSON.parse(run(1, '--json', 'rollout', ...fleet));
assert.equal(conflicts.length, 1);
const [issue] = conflicts;
assert.equal(issue.code, 'disjoint_rules');
assert.equal(issue.key, 'JOB_EVENT_FORMAT');
console.log(`A + B + C: ${issue.key} — ${issue.message}`);

const plan = JSON.parse(run(0, '--json', 'schedule', ...fleet));
assert.deepEqual(plan.windows, [{ first: 1, last: 2 }, { first: 2, last: 3 }]);
const dir = mkdtempSync(join(tmpdir(), 'envledger-demo-'));
try {
  for (const { first, last } of plan.windows) {
    const contracts = fleet.slice(first - 1, last);
    const sample = run(0, 'fixture', ...contracts);
    const path = join(dir, 'shared.env');
    writeFileSync(path, sample);
    for (const contract of contracts) run(0, 'check', contract, path);
    console.log(`Verified ${'ABC'.slice(first - 1, last).split('').join(' + ')}: ${sample.trim()}`);
  }
} finally {
  rmSync(dir, { recursive: true, force: true });
}
