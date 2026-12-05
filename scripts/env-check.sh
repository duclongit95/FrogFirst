#!/usr/bin/env bash
# FrogFirst - environment check. Writes everything to logs/env-check.txt
cd "$(dirname "$0")/.." || exit 1
mkdir -p logs
OUT=logs/env-check.txt
{
  echo "=== date: $(date)"
  echo "=== sw_vers"; sw_vers
  echo "=== uname -m: $(uname -m)"
  echo "=== shell: $SHELL"
  echo "=== PATH: $PATH"
  echo "=== node: $(node -v 2>&1)  npm: $(npm -v 2>&1)"
  echo "=== docker"; docker version --format '{{.Client.Version}} / server {{.Server.Version}}' 2>&1; docker compose version 2>&1
  echo "=== which"; for c in codex claude agy gemini ollama lms openssl osascript pbcopy mdfind lsof launchctl; do printf '%-10s %s\n' "$c" "$(command -v $c || echo '-')"; done
  echo "=== npm global prefix: $(npm prefix -g 2>&1)"
  echo "=== nvm: ${NVM_DIR:-none}"
  echo "=== env flags"; for v in GEMINI_API_KEY GOOGLE_API_KEY GOOGLE_GENAI_USE_VERTEXAI CLAUDE_CODE_OAUTH_TOKEN; do [ -n "${!v}" ] && echo "$v=set" || echo "$v=unset"; done
  echo "=== /Applications"; ls /Applications
  echo "=== ~/Applications"; ls ~/Applications 2>&1
  echo "=== bundle ids"; for a in /Applications/*Copilot*.app /Applications/ChatGPT.app /Applications/Antigravity.app; do [ -e "$a" ] && echo "$a -> $(mdls -name kMDItemCFBundleIdentifier -raw "$a")"; done
  echo "=== ports"; lsof -nP -iTCP:7777 -sTCP:LISTEN 2>&1; lsof -nP -iTCP:8080 -sTCP:LISTEN 2>&1; lsof -nP -iTCP:11434 -sTCP:LISTEN 2>&1
  for c in codex claude agy gemini ollama; do
    if command -v $c >/dev/null; then
      echo; echo "################ $c --version"; $c --version 2>&1 | head -5
      echo "################ $c --help"; $c --help 2>&1 | head -150
    fi
  done
  command -v codex >/dev/null && { echo "################ codex exec --help"; codex exec --help 2>&1 | head -150; }
  command -v claude >/dev/null && { echo "################ claude auth check"; echo "Reply with exactly the word OK" | perl -e "alarm 90; exec @ARGV" claude -p --output-format text 2>&1 | tail -5; }
} > "$OUT" 2>&1
echo "Done -> $OUT"
