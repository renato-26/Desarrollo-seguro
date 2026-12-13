import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
const root = fileURLToPath(new URL('../../', import.meta.url));
test('EVA4: el escáner de seguridad propio devuelve estado de salida cero', () => {
  const run = spawnSync(process.execPath, ['scripts/eva4/security-gate.mjs'], {cwd:root,encoding:'utf8'});
  assert.equal(run.status,0,run.stdout+'\n'+run.stderr);
});
