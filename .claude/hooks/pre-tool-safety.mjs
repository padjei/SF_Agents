#!/usr/bin/env node
// Pre-tool safety hook: blocks destructive delete operations.
// Reads the tool input from stdin as JSON and emits a PreToolUse permission decision.
// Cross-platform (Node): no bash/python3 dependency.

const BLOCKED_PATTERNS = [
  /rm\s+-rf/i,
  /rm\s+-r/i,
  /rmdir/i,
  /sf\s+org\s+delete/i,
  /sfdx\s+force:org:delete/i,
  /DROP\s+TABLE/i,
  /DROP\s+DATABASE/i,
  /truncate/i,
  /force:mdapi:deploy.*destructive/i,
];

const chunks = [];
for await (const chunk of process.stdin) chunks.push(chunk);

let command = '';
try {
  const data = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
  command = data?.tool_input?.command ?? '';
} catch {
  command = '';
}

for (const pattern of BLOCKED_PATTERNS) {
  if (pattern.test(command)) {
    process.stdout.write(JSON.stringify({
      hookSpecificOutput: {
        hookEventName: 'PreToolUse',
        permissionDecision: 'deny',
        permissionDecisionReason:
          `Blocked destructive operation matching /${pattern.source}/. ` +
          `Ask for explicit permission to proceed.`,
      },
    }));
    process.exit(0);
  }
}

// No match: stay silent and defer to the normal permission flow.
process.exit(0);
