#!/bin/bash
# Post-deploy hook: logs deployment result with timestamp

LOG_DIR="/Users/srinip/claude-arch-sdlc/sdlc/reports/output/deploy-logs"
mkdir -p "$LOG_DIR"

TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
LOG_FILE="$LOG_DIR/deploy-$(date '+%Y%m%d').log"

INPUT=$(cat)
STATUS=$(echo "$INPUT" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d.get('tool_response', {}).get('status', 'unknown'))" 2>/dev/null || echo "unknown")

echo "[$TIMESTAMP] Deployment completed — status: $STATUS" >> "$LOG_FILE"
echo "[$TIMESTAMP] Detail: $(echo "$INPUT" | python3 -c "import json,sys; d=json.load(sys.stdin); print(str(d.get('tool_response',''))[:200])" 2>/dev/null)" >> "$LOG_FILE"

exit 0
