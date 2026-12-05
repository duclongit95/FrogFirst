#!/usr/bin/env bash
# FrogFirst - first-time setup on macOS.
set -euo pipefail
cd "$(dirname "$0")/.."

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }

command -v node >/dev/null || { red "Node.js not found. Install with: brew install node"; exit 1; }
NODE_MAJOR=$(node -p 'process.versions.node.split(".")[0]')
[ "$NODE_MAJOR" -ge 20 ] || { red "Node.js >= 20 required (found $(node -v))"; exit 1; }

command -v docker >/dev/null || { red "Docker not found. Install Docker Desktop: https://www.docker.com/products/docker-desktop/"; exit 1; }
if ! docker info >/dev/null 2>&1; then
  echo "Starting Docker Desktop..."
  open -a Docker || true
  for _ in $(seq 1 60); do docker info >/dev/null 2>&1 && break; sleep 2; done
  docker info >/dev/null 2>&1 || { red "Docker Desktop is not running."; exit 1; }
fi

if [ ! -f .env ]; then
  TOKEN=$(openssl rand -base64 32 | tr -d '+/=\n')
  sed "s|^BRIDGE_TOKEN=.*|BRIDGE_TOKEN=${TOKEN}|" .env.example > .env
  chmod 600 .env
  green "Created .env with a random BRIDGE_TOKEN"
else
  echo ".env already exists - keeping it"
fi
mkdir -p logs

docker compose up -d --build

PORT=$(grep -E '^FROGFIRST_PORT=' .env | cut -d= -f2); PORT=${PORT:-8080}
green "FrogFirst is running at http://127.0.0.1:${PORT}"
echo "Next: start the AI bridge with ./scripts/bridge.sh start (or install it: ./scripts/bridge.sh install)"
