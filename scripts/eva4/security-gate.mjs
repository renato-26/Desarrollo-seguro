#!/usr/bin/env node
/** Regla SAST acotada a código propio. No sustituye un SAST completo. */
import { readdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const dirs = ['backend/src', 'frontend/src'];
const rules = [
  ['evaluación dinámica', /\beval\s*\(/g],
  ['constructor Function dinámico', /\bnew\s+Function\s*\(/g],
  ['JavaScript incrustado de React', /\bdangerouslySetInnerHTML\b/g],
  ['escritura directa innerHTML', /\.innerHTML\s*=/g],
  ['desactivación de verificación TLS', /rejectUnauthorized\s*:\s*false\b/g],
  ['ejecución de comandos del sistema', /\bexecSync\s*\(/g]
];
async function* walk(dir) {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) yield* walk(full);
    else if (entry.isFile() && /\.(?:js|jsx|mjs|cjs)$/.test(entry.name)) yield full;
  }
}
let checked = 0;
const findings = [];
for (const dir of dirs) {
  for await (const file of walk(path.join(root, dir))) {
    checked++;
    const source = await readFile(file, 'utf8');
    for (const [name, regex] of rules) {
      for (const match of source.matchAll(regex)) {
        const line = source.slice(0, match.index).split('\n').length;
        findings.push(`${path.relative(root, file)}:${line}: ${name}`);
      }
    }
  }
}
console.log(`Control estático EVA4: ${checked} archivos de backend/frontend revisados`);
if (findings.length) {
  console.error(findings.join('\n'));
  console.error('BLOQUEO: revisar y corregir hallazgos antes de publicar.');
  process.exitCode = 1;
} else console.log('OK: no se detectaron los patrones peligrosos definidos.');
