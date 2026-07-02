#!/bin/bash
# Session end hook: archives session activity summary

LOG_DIR="/Users/srinip/claude-arch-sdlc/sdlc/reports/output/session-logs"
mkdir -p "$LOG_DIR"

TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
LOG_FILE="$LOG_DIR/session-$(date '+%Y%m%d-%H%M%S').log"

echo "Session ended: $TIMESTAMP" > "$LOG_FILE"
echo "Project: Salesforce SDLC Multi-Agent" >> "$LOG_FILE"
echo "Working dir: /Users/srinip/claude-arch-sdlc/sdlc" >> "$LOG_FILE"

exit 0
