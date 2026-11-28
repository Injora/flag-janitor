#!/usr/bin/env bash
# make check — is this machine ready? Run before anything else, and again after `make up`.
cd "$(dirname "$0")/.."
FAIL=0
ok()  { echo "  ✓ $*"; }
bad() { echo "  ✗ $*"; FAIL=1; }
need() { # need <command> <hint>
  command -v "$1" >/dev/null && ok "$1 ($("$1" --version 2>&1 | head -1))" || bad "$1 missing — $2"
}

echo "Prerequisites"
need git    "https://git-scm.com"
need make   "install your platform's build tools"
need curl   "install curl"
need uvx    "install uv: https://docs.astral.sh/uv/getting-started/installation/"
need flagsmith "npm install -g @flagsmith/cli"
need claude "install Claude Code: https://docs.claude.com/en/docs/claude-code"
if docker info >/dev/null 2>&1; then
  docker compose version >/dev/null 2>&1 && ok "docker + compose v2 (daemon running)" || bad "docker compose v2 missing"
else bad "docker not installed or daemon not running"; fi
node -e 'process.exit(+process.versions.node.split(".")[0] >= 22 ? 0 : 1)' 2>/dev/null \
  && ok "node $(node -v)" || bad "Node.js 22+ required: https://nodejs.org"
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)' 2>/dev/null \
  && ok "$(python3 -V)" || bad "Python 3.11+ required"
if command -v gh >/dev/null; then
  gh auth status >/dev/null 2>&1 && ok "gh (authenticated)" || bad "gh not logged in — run: gh auth login (needed for cleanup PRs)"
else bad "gh missing — https://cli.github.com (needed for cleanup PRs)"; fi

echo "Flagsmith"
[ -f .env ] && { set -a; . ./.env; set +a; }
if curl -sf "${FLAGSMITH_API_URL:-http://localhost:8000}/health/liveness/" >/dev/null; then
  ok "instance up at ${FLAGSMITH_API_URL:-http://localhost:8000}"
else
  echo "  - instance not running yet (run: make up)"
  unset FLAGSMITH_ORG_API_KEY
fi

echo "MCP server (first run builds it: ~90s)"
python3 bootstrap/mcp_handshake.py || FAIL=1

[ "$FAIL" = 0 ] && echo "Ready." || echo "Not ready — fix the ✗ lines above."
exit "$FAIL"
