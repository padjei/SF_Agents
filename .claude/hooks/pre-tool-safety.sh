#!/bin/bash
# Pre-tool safety hook: blocks destructive delete operations
# Reads the tool input from stdin as JSON

INPUT=$(cat)
TOOL_INPUT=$(echo "$INPUT" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('tool_input', {}).get('command', ''))" 2>/dev/null || echo "")

BLOCKED_PATTERNS=(
    "rm -rf"
    "rm -r"
    "rmdir"
    "sf org delete"
    "sfdx force:org:delete"
    "DROP TABLE"
    "DROP DATABASE"
    "truncate"
    "force:mdapi:deploy.*destructive"
)

for pattern in "${BLOCKED_PATTERNS[@]}"; do
    if echo "$TOOL_INPUT" | grep -qi "$pattern"; then
        echo "{\"decision\": \"block\", \"reason\": \"Blocked destructive operation matching '$pattern'. Use explicit permission to proceed.\"}"
        exit 0
    fi
done

echo "{\"decision\": \"approve\"}"
exit 0
