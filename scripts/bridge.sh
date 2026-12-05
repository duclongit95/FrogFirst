#!/usr/bin/env bash
# FrogFirst Host AI Bridge manager (macOS).
#   ./scripts/bridge.sh start|stop|restart|status|logs [-f]|install|uninstall|run
set -u
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
BRIDGE="$ROOT/host-bridge/bridge.mjs"
LOG_DIR="$ROOT/logs"
LOG="$LOG_DIR/bridge.log"
PID_FILE="$LOG_DIR/bridge.pid"
LABEL="com.frogfirst.bridge"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
# launchd cannot write into TCC-protected folders (Desktop/Documents), so LaunchAgent logs live here:
LD_LOG_DIR="$HOME/Library/Logs/FrogFirst"
UID_NUM="$(id -u)"
mkdir -p "$LOG_DIR"

env_val() { grep -E "^$1=" "$ROOT/.env" 2>/dev/null | tail -1 | cut -d= -f2- | tr -d '"'"'"; }
PORT="$(env_val BRIDGE_PORT)"; PORT="${PORT:-7777}"
HOST="$(env_val BRIDGE_HOST)"; HOST="${HOST:-127.0.0.1}"

green() { printf '\033[32m%s\033[0m\n' "$*"; }
red()   { printf '\033[31m%s\033[0m\n' "$*"; }
yellow(){ printf '\033[33m%s\033[0m\n' "$*"; }

node_bin() {
  local n; n="$(command -v node || true)"
  [ -z "$n" ] && { red "node not found on PATH"; exit 1; }
  local major; major="$("$n" -p 'process.versions.node.split(".")[0]')"
  [ "$major" -ge 20 ] || { red "Node >= 20 required (found $("$n" -v))"; exit 1; }
  echo "$n"
}

healthy() { curl -s -m 2 --noproxy '*' "http://$HOST:$PORT/health" 2>/dev/null | grep -q '"ok":true'; }

# PIDs of processes whose command line contains bridge.mjs (never kill anything else)
bridge_pids() {
  local pids=""
  if [ -f "$PID_FILE" ]; then
    local p; p="$(cat "$PID_FILE")"
    if [ -n "$p" ] && ps -p "$p" -o command= 2>/dev/null | grep -q 'bridge.mjs'; then pids="$p"; fi
  fi
  for p in $(lsof -nP -t -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null); do
    ps -p "$p" -o command= 2>/dev/null | grep -q 'bridge.mjs' && pids="$pids $p"
  done
  echo "$pids" | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -u | tr '\n' ' '
}

launchd_loaded() { launchctl print "gui/$UID_NUM/$LABEL" >/dev/null 2>&1; }
launchd_info() {
  launchd_loaded || { echo "launchd   : not loaded"; return; }
  launchctl print "gui/$UID_NUM/$LABEL" 2>/dev/null | grep -E '^\s*(state|pid|runs|last exit code|last exit reason|spawn type) =' | sed 's/^\s*/launchd   : /'
}

wait_healthy() {
  for _ in $(seq 1 30); do healthy && return 0; sleep 0.5; done
  return 1
}

port_owner_hint() {
  local owner; owner="$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null | tail -n +2)"
  [ -n "$owner" ] && { yellow "Port $PORT is used by:"; echo "$owner"; }
}

cmd_start() {
  if healthy; then green "Bridge already running on http://$HOST:$PORT"; return 0; fi
  if [ -f "$PLIST" ]; then
    launchd_loaded || launchctl bootstrap "gui/$UID_NUM" "$PLIST"
    launchctl kickstart -k "gui/$UID_NUM/$LABEL" >/dev/null 2>&1 || true
  else
    local n; n="$(node_bin)"
    # run in its own session so Ctrl+C / closing the Terminal never reaches the bridge
    if command -v perl >/dev/null 2>&1; then
      nohup perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die' "$n" "$BRIDGE" --log "$LOG" >> "$LOG_DIR/bridge.out.log" 2>&1 < /dev/null &
    else
      nohup "$n" "$BRIDGE" --log "$LOG" >> "$LOG_DIR/bridge.out.log" 2>&1 < /dev/null &
    fi
    echo $! > "$PID_FILE"
    disown 2>/dev/null || true
  fi
  if wait_healthy; then green "Bridge running on http://$HOST:$PORT (you can close this Terminal)"; else
    red "Bridge did not become healthy within 15 s."; port_owner_hint; echo "--- last log lines:"; tail -15 "$LOG" 2>/dev/null; tail -5 "$LOG_DIR/bridge.out.log" 2>/dev/null; return 1; fi
}

cmd_stop() {
  if [ -f "$PLIST" ] && launchd_loaded; then
    launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
    yellow "Stopped the LaunchAgent (autostart resumes on next login or with: ./scripts/bridge.sh start)"
  fi
  local pids; pids="$(bridge_pids)"
  if [ -n "${pids// /}" ]; then
    kill $pids 2>/dev/null || true
    for _ in $(seq 1 10); do sleep 0.3; [ -z "$(bridge_pids | tr -d ' ')" ] && break; done
    pids="$(bridge_pids)"; [ -n "${pids// /}" ] && kill -9 $pids 2>/dev/null || true
    green "Bridge stopped"
  else
    echo "Bridge is not running"
    if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then port_owner_hint; yellow "(not a FrogFirst bridge – left untouched)"; fi
  fi
  rm -f "$PID_FILE"
}

cmd_status() {
  local pids; pids="$(bridge_pids | xargs)"
  echo "running   : $([ -n "$pids" ] && echo "yes (pid $pids)" || echo no)"
  echo "healthy   : $(healthy && echo "yes – http://$HOST:$PORT" || echo no)"
  if [ -f "$PLIST" ]; then echo "autostart : installed ($(launchd_loaded && echo loaded || echo 'not loaded'))"; launchd_info
    echo "launchd log: $LD_LOG_DIR/bridge.err.log"; tail -5 "$LD_LOG_DIR/bridge.err.log" 2>/dev/null | sed 's/^/  | /'; else echo "autostart : not installed (./scripts/bridge.sh install)"; fi
  echo "log       : $LOG"
  echo "stdout    : $LOG_DIR/bridge.out.log"
  healthy && curl -s -m 2 --noproxy '*' "http://$HOST:$PORT/health" && echo
}

cmd_install() {
  local n; n="$(node_bin)"
  # launchd starts with a tiny PATH – capture the user's full PATH so codex/claude/agy are found.
  local extra="/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:$HOME/.local/bin:$HOME/.npm-global/bin:$HOME/.bun/bin"
  local npm_bin; npm_bin="$(npm prefix -g 2>/dev/null)/bin"
  [ -n "${NVM_BIN:-}" ] && extra="$extra:$NVM_BIN"
  local path_value; path_value="$(printf '%s' "$PATH:$extra:$npm_bin:/usr/bin:/bin:/usr/sbin:/sbin" | tr ':' '\n' | awk 'NF && !seen[$0]++' | paste -sd: -)"
  mkdir -p "$HOME/Library/LaunchAgents" "$LD_LOG_DIR"
  [ -f "$PLIST" ] && launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
  cmd_stop >/dev/null 2>&1 || true
  cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$n</string>
    <string>$BRIDGE</string>
    <string>--log</string>
    <string>$LOG</string>
  </array>
  <key>WorkingDirectory</key><string>$LD_LOG_DIR</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>StandardOutPath</key><string>$LD_LOG_DIR/bridge.out.log</string>
  <key>StandardErrorPath</key><string>$LD_LOG_DIR/bridge.err.log</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key><string>$path_value</string>
    <key>HOME</key><string>$HOME</string>
    <key>LANG</key><string>${LANG:-en_US.UTF-8}</string>
  </dict>
</dict>
</plist>
PLIST
  plutil -lint "$PLIST" >/dev/null || { red "Invalid plist"; return 1; }
  launchctl bootstrap "gui/$UID_NUM" "$PLIST"
  if wait_healthy; then
    green "LaunchAgent installed: the bridge now starts automatically at login ($PLIST)"
  else
    red "LaunchAgent installed but the bridge is not healthy yet."
    launchd_info
    tail -8 "$LD_LOG_DIR/bridge.err.log" 2>/dev/null
    if grep -qi 'operation not permitted\|EPERM' "$LD_LOG_DIR/bridge.err.log" 2>/dev/null; then
      yellow "macOS is blocking access to $ROOT (Desktop is a protected folder)."
      yellow "Fix: System Settings → Privacy & Security → Full Disk Access → + → add: $(readlink -f "$n" 2>/dev/null || echo "$n")"
      yellow "Then run: ./scripts/bridge.sh restart"
    fi
    return 1
  fi
}

cmd_uninstall() {
  launchctl bootout "gui/$UID_NUM/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  green "LaunchAgent removed (bridge will no longer start at login)"
}

case "${1:-}" in
  start) cmd_start ;;
  stop) cmd_stop ;;
  restart) cmd_stop >/dev/null 2>&1; cmd_start ;;
  status) cmd_status ;;
  logs) if [ "${2:-}" = "-f" ]; then tail -n 50 -f "$LOG"; else tail -n 80 "$LOG" 2>/dev/null || echo "(no log yet)"; fi ;;
  install) cmd_install ;;
  uninstall) cmd_uninstall ;;
  run) exec "$(node_bin)" "$BRIDGE" ;;
  *) echo "usage: $0 {start|stop|restart|status|logs [-f]|install|uninstall|run}"; exit 2 ;;
esac
