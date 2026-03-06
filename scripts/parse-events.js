#!/usr/bin/env node
// parse-events.js — Parse Codex JSONL events into structured data.
// Usage: node scripts/parse-events.js <events.jsonl>
// Outputs a single JSON object to stdout.

const fs = require('fs');

const file = process.argv[2];
if (!file) {
  console.log('{}');
  process.exit(0);
}

let content;
try {
  content = fs.readFileSync(file, 'utf8');
} catch (e) {
  console.log('{}');
  process.exit(0);
}

const lines = content.split('\n').filter(l => l.trim());
const events = [];
for (const line of lines) {
  try { events.push(JSON.parse(line)); } catch (e) { /* skip malformed */ }
}

// Extract final agent message
let finalMsg = '';
const commands = [];
for (const e of events) {
  const item = e.item || {};
  if (e.type === 'item.completed' && item.type === 'agent_message') {
    finalMsg = item.text || '';
  }
  if (e.type === 'item.completed' && item.type === 'command_execution' && item.command) {
    commands.push(item.command);
  }
}

// Extract files modified from commands (heuristic patterns)
const fileSet = new Set();
const patterns = [
  /Set-Content\s+(?:-(?:NoNewline|Path)\s+)*(\S+)/gi,
  /Out-File\s+(?:-FilePath\s+)?(\S+)/gi,
  />\s*(\S+)/g,
  />>\s*(\S+)/g,
  /tee\s+(\S+)/g,
  /cp\s+\S+\s+(\S+)/g,
  /mv\s+\S+\s+(\S+)/g,
  /touch\s+(\S+)/g,
  /cat\s*>\s*(\S+)/g,
];
for (const cmd of commands) {
  for (const pat of patterns) {
    pat.lastIndex = 0;
    let m;
    while ((m = pat.exec(cmd)) !== null) {
      const f = m[1].replace(/["']/g, '');
      if (f && !f.startsWith('-')) fileSet.add(f);
    }
  }
}

// Extract token usage from turn.completed
let tokenUsage = {};
for (const e of events) {
  if (e.type === 'turn.completed' && e.usage) {
    tokenUsage = e.usage;
  }
}

const result = {
  final_message: finalMsg,
  commands_run: commands,
  files_modified: [...fileSet].sort(),
  token_usage: tokenUsage,
};

console.log(JSON.stringify(result));
