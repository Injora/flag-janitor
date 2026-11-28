# Keep in sync with .mcp.json
MCP_SPEC := git+https://github.com/Flagsmith/flagsmith.git@v2.295.2\#subdirectory=mcp

.PHONY: check up demo agent clean

## check: is this machine ready? prerequisites + timed MCP handshake (run first, and again after make up)
check:
	@./bootstrap/check.sh

## up: start Flagsmith, bootstrap org/project/keys into .env, pre-build the MCP server
up:
	@command -v docker >/dev/null || { echo "Install Docker: https://docs.docker.com/get-docker/"; exit 1; }
	@command -v uvx >/dev/null || { echo "Install uv: https://docs.astral.sh/uv/getting-started/installation/"; exit 1; }
	@command -v node >/dev/null || { echo "Install Node.js 22+: https://nodejs.org"; exit 1; }
	@command -v python3 >/dev/null || { echo "Install Python 3.11+"; exit 1; }
	@command -v flagsmith >/dev/null || { echo "Install the Flagsmith CLI: npm install -g @flagsmith/cli"; exit 1; }
	docker compose up -d
	./bootstrap/init.sh
	@# First uvx build takes ~90s; Claude Code gives MCP servers 30s to start. Build it now.
	@echo "Pre-building Flagsmith MCP server (first time ~90s)..."
	@uvx --from "$(MCP_SPEC)" python -c "" && echo "MCP server ready"

## demo: serve the demo app on :3000 (needs `make up` first)
demo:
	@set -a && . ./.env && set +a && node --watch demo-app/server.js

## agent: launch Claude Code with .env loaded so .mcp.json can resolve the API key.
## Project settings only: your personal CLAUDE.md/plugins don't leak in (reproducible, ~35% fewer tokens per turn).
MODEL ?= opus
agent:
	@set -a && . ./.env && set +a && claude --setting-sources project,local --model $(MODEL)

## clean: stop everything and DELETE the Flagsmith database volume
clean:
	docker compose down -v
	rm -f flagsmith.json
