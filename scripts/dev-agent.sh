#!/usr/bin/env bash
# FrogFirst dev agent - lets the assistant run a FIXED whitelist of docker/bridge commands
# on this Mac by dropping a request file into logs/agent/. Nothing else can be executed.
#
#   ./scripts/dev-agent.sh        # keep it running in a Terminal tab; Ctrl+C to stop
#
# Request file : logs/agent/request   (one line: <action> [service])
# Result file  : logs/agent/result.txt (ends with a line "__DONE__ <id> exit=<code>")
set -u
cd "$(dirname "$0")/.." || exit 1
DIR=logs/agent
mkdir -p "$DIR"
SERVICES="backend frontend mongo"

run_action() {
  local action="$1" svc="${2:-}"
  if [ -n "$svc" ] && ! [[ " $SERVICES " == *" $svc "* ]]; then echo "unknown service: $svc"; return 2; fi
  case "$action" in
    ps)       docker compose ps -a ;;
    rebuild)  docker compose up -d --build $svc 2>&1 && sleep 6 && docker compose ps -a ;;
    up)       docker compose up -d 2>&1 && docker compose ps -a ;;
    restart)  docker compose restart $svc 2>&1 && docker compose ps -a ;;
    logs)     docker compose logs --tail 150 --no-color $svc 2>&1 | grep -v '"c":"NETWORK"\|"c":"ACCESS"' ;;
    health)   curl -s -m 5 http://127.0.0.1:${FROGFIRST_PORT:-8080}/api/health; echo ;;
    bridge-status|bridge-start|bridge-stop|bridge-restart|bridge-logs)
              if [ -x scripts/bridge.sh ]; then ./scripts/bridge.sh "${action#bridge-}" 2>&1; else echo "bridge.sh not available yet"; fi ;;
    *)        echo "action not allowed: $action"; return 2 ;;
  esac
}

echo "FrogFirst dev agent watching $DIR/request (Ctrl+C to stop)"
while true; do
  if [ -f "$DIR/request" ]; then
    read -r action svc _ < "$DIR/request" || true
    rm -f "$DIR/request"
    id=$(date +%s)
    echo "[$(date '+%H:%M:%S')] $action $svc"
    { echo "# $action $svc @ $(date)"; run_action "$action" "$svc"; echo "__DONE__ $id exit=$?"; } > "$DIR/result.tmp" 2>&1
    mv "$DIR/result.tmp" "$DIR/result.txt"
  fi
  sleep 2
done
