#!/usr/bin/env bash
# FrogFirst dev agent - lets the assistant run a FIXED whitelist of swift build/test/app commands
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

run_action() {
  local action="$1"
  case "$action" in
    env)      sw_vers; uname -m; xcode-select -p; xcodebuild -version 2>&1; swift --version 2>&1
              ls -d /Applications/Xcode*.app 2>&1; which claude agy 2>&1 ;;
    swift-build) (cd macos && swift build 2>&1 | grep -v '^\[' | tail -200; exit "${PIPESTATUS[0]}") ;;
    swift-test)  (cd macos && swift test 2>&1 | tail -200; exit "${PIPESTATUS[0]}") ;;
    app-bundle)  ./macos/scripts/make-app.sh 2>&1 | tail -80 ;;
    app-open)    open "$HOME/Applications/FrogFirst.app" 2>&1; sleep 3; pgrep -fl FrogFirst.app ;;
    app-quit)    osascript -e 'tell application "FrogFirst" to quit' 2>&1; sleep 2; pgrep -fl FrogFirst.app || echo stopped ;;
    app-log)     /usr/bin/log show --last 5m --style compact --predicate 'process == "FrogFirst"' 2>&1 | tail -120 ;;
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
