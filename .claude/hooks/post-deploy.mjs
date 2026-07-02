#!/usr/bin/env node
// Post-deploy hook: logs deployment result with a timestamp.
// Cross-platform (Node): paths resolved from CLAUDE_PROJECT_DIR, no hardcoded machine paths.

import { mkdirSync, appendFileSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const projectDir =
  process.env.CLAUDE_PROJECT_DIR ??
  resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');

const pad = (n) => String(n).padStart(2, '0');
const now = new Date();
const timestamp =
  `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ` +
  `${pad(now.getHours())}:${pad(now.getMinutes())}:${pad(now.getSeconds())}`;
const dateStamp = `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}`;

const logDir = join(projectDir, 'reports', 'output', 'deploy-logs');
mkdirSync(logDir, { recursive: true });
const logFile = join(logDir, `deploy-${dateStamp}.log`);

const chunks = [];
for await (const chunk of process.stdin) chunks.push(chunk);

let status = 'unknown';
let detail = '';
try {
  const data = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
  const resp = data?.tool_response ?? {};
  status = (resp && typeof resp === 'object' ? resp.status : undefined) ?? 'unknown';
  detail = (typeof resp === 'string' ? resp : JSON.stringify(resp)).slice(0, 200);
} catch {
  // keep defaults
}

appendFileSync(logFile, `[${timestamp}] Deployment completed — status: ${status}\n`);
appendFileSync(logFile, `[${timestamp}] Detail: ${detail}\n`);
