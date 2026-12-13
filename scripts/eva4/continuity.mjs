#!/usr/bin/env node
// Observación pasiva de continuidad: no cambia ALB ni elimina targets.
import { mkdir, writeFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { performance } from 'node:perf_hooks';
const [base, secondsRaw = '120', periodRaw = '1000'] = process.argv.slice(2);
const seconds = Number(secondsRaw), intervalMs = Number(periodRaw);
if (!base || !/^https:\/\//.test(base) || !Number.isInteger(seconds) || seconds < 10 || seconds > 1800 ||
    !Number.isInteger(intervalMs) || intervalMs < 300 || intervalMs > 10000) {
  console.error('Uso: node scripts/eva4/continuity.mjs https://dominio-ejemplo 120 1000');
  process.exit(2);
}
const file = resolve('reports/eva4/continuity.csv');
await mkdir(dirname(file), {recursive:true});
const rows = ['utc,http_status,latency_ms,commit,outcome'];
const end = Date.now() + seconds * 1000;
let requests = 0, failures = 0, consecutive = 0, maxConsecutive = 0;
while(Date.now() < end) {
  const started = performance.now();
  const utc = new Date().toISOString();
  let status = 0, commit = '', outcome = 'FAIL';
  try {
    const target = new URL('/api/version', base);
    target.searchParams.set('probe', String(Date.now()));
    const res = await fetch(target, {headers: {'Cache-Control':'no-store','Accept':'application/json'}, signal: AbortSignal.timeout(5000)});
    status = res.status;
    const data = await res.json();
    commit = typeof data.commit === 'string' ? data.commit : '';
    if(res.ok && /^[a-f0-9]{40}$/.test(commit)) outcome = 'OK';
  } catch { /* ausencia temporal de respuesta = falla observada */ }
  requests++;
  if(outcome === 'FAIL') { failures++; consecutive++; maxConsecutive=Math.max(maxConsecutive,consecutive); }
  else consecutive = 0;
  rows.push(`${utc},${status},${(performance.now()-started).toFixed(0)},${commit},${outcome}`);
  console.log(`${utc} status=${status||'ERROR'} ${outcome} ${commit.slice(0,12)}`);
  await new Promise(r=>setTimeout(r,intervalMs));
}
await writeFile(file,rows.join('\n')+'\n');
console.log(`Resultados: ${requests} solicitudes, ${failures} fallas, mayor racha de fallas ${maxConsecutive} sondeos`);
console.log(`Evidencia: ${file} (las ráfagas de sondeos son una aproximación, no una medición exacta de downtime)`);
if(failures) process.exitCode = 1;
