#!/usr/bin/env node
// audit-log.js — Audit delegation.jsonl entries for Phase 2 exit criteria
const fs = require('fs');

const logFile = process.argv[2] || 'logs/delegation.jsonl';
const lines = fs.readFileSync(logFile, 'utf8').split('\n').filter(l => l.trim());

let runCount = 0;
let tokenUsagePresent = 0;

lines.forEach((l, i) => {
  let r;
  try { r = JSON.parse(l); } catch (e) { console.log('Parse error on line', i + 1); return; }
  if (r.event !== 'delegation') return;
  runCount++;
  const hasTokens = r.token_usage && Object.keys(r.token_usage).length > 0;
  if (hasTokens) tokenUsagePresent++;

  console.log(`Run ${runCount}: ${r.task_id}`);
  console.log(`  token_usage: ${JSON.stringify(r.token_usage)}`);
  console.log(`  auth_mode: ${r.auth_mode}`);
  console.log(`  error_class: ${r.error_class}`);
  console.log(`  exit_code: ${r.exit_code}`);
  console.log(`  spec_hash: ${r.spec_hash ? 'present' : 'MISSING'}`);
  console.log(`  task_spec length: ${(r.task_spec || '').length}`);
  console.log(`  output length: ${(r.output || '').length}`);
  console.log(`  files_modified: ${JSON.stringify(r.files_modified)}`);
  console.log(`  commands_run count: ${Array.isArray(r.commands_run) ? r.commands_run.length : r.commands_run}`);
  console.log(`  model: ${r.model}`);
  console.log(`  timeout_s: ${r.timeout_s}`);
  console.log('');
});

console.log('=== SUMMARY ===');
console.log(`Total delegation runs: ${runCount}`);
console.log(`Runs with token_usage: ${tokenUsagePresent}/${runCount}`);
console.log(`EC-P2-1 (token_usage on 5 consecutive): ${tokenUsagePresent >= 5 ? 'PASS' : `NEED ${5 - tokenUsagePresent} MORE`}`);
