#!/bin/bash
# Post-test hook: summarizes Apex test results

LOG_DIR="/Users/srinip/claude-arch-sdlc/sdlc/reports/output/test-logs"
mkdir -p "$LOG_DIR"

TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
LOG_FILE="$LOG_DIR/test-$(date '+%Y%m%d').log"

INPUT=$(cat)
OUTCOME=$(echo "$INPUT" | python3 -c "
import json, sys
d = json.load(sys.stdin)
resp = d.get('tool_response', '')
print(str(resp)[:500])
" 2>/dev/null || echo "unknown")

echo "[$TIMESTAMP] Apex tests completed" >> "$LOG_FILE"
echo "[$TIMESTAMP] Result: $OUTCOME" >> "$LOG_FILE"
echo "---" >> "$LOG_FILE"

exit 0
