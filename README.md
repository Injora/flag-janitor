# flag-janitor

*Self-hosted Flagsmith, plus an agent that cleans up after itself.*

> Full README in progress — "what you get" and "how Flagsmith is used" land here next.

## Quickstart

**Prerequisites:** Docker with Compose v2, `git`, `make`, `curl`, Python 3.11+, Node.js 22+, [uv](https://docs.astral.sh/uv/getting-started/installation/), the Flagsmith CLI (`npm install -g @flagsmith/cli`), and [Claude Code](https://docs.claude.com/en/docs/claude-code) for the agent. The [GitHub CLI](https://cli.github.com) (`gh`, logged in) is only needed for cleanup PRs.

```bash
git clone https://github.com/Injora/flag-janitor && cd flag-janitor
make up      # Flagsmith + Postgres on localhost:8000, bootstrapped; keys written to .env (~3-5 min first time)
make demo    # demo shop on http://localhost:3000 — flag checkout_cta already rolling out at 50%
```

In a second terminal:

```bash
make agent   # Claude Code with the Flagsmith MCP server; approve the "flagsmith" server when asked
```

Then ask it, for example:

```
/flag-janitor Ship this: test a free-delivery banner above the product title, variant text "Free delivery by tomorrow"
/flag-janitor Find stale flags and clean them up
```

Dashboard: http://localhost:8000 — log in as `admin@example.com` with `ADMIN_PASSWORD` from `.env`. `make clean` deletes everything (including the database).

## Configuration

All in `.env` (created from `.env.example` by `make up`; every variable is commented there).

| Variable | Default | Meaning |
|---|---|---|
| `FLAG_SCAN_PATHS` | `demo-app` | Paths scanned for flag references (orphan rule + code references sent to Flagsmith) |
| `FLAG_STALE_AFTER_DAYS` | `0` | A flag where one value serves 100% is stale once at least this old. **`0` is a demo default** so the sample flag qualifies immediately — use **14** or more in a real project, so a flag that just hit 100% isn't cleaned up before it has proven itself. |
| `FLAG_MAX_AGE_DAYS` | `90` | Any flag older than this is stale, decided or not |
| `FLAG_DEPLOY_BRANCH` | `main` | `retire.sh` only deletes a flag once its cleanup PR is merged here |
| `ROLLOUT_VERIFY_SAMPLE` / `ROLLOUT_VERIFY_TOLERANCE` | `2000` / `3` | Identities evaluated after each rollout gate, and allowed gap in points (0% and 100% must be exact) |

The instance binds to `127.0.0.1` only. Flagsmith's own `DJANGO_SECRET_KEY` defaults in `docker-compose.yml` are upstream's and are only acceptable because of that — change them before exposing the instance to any network.

## Why the flag is deleted after the PR merges

Cleanup has two halves — remove the flag check from the code, and delete the flag from Flagsmith — and the order between them is a correctness requirement, not a preference.

Until the code without the flag check ships, the running code still asks Flagsmith for the flag. Delete the flag first and that lookup fails over to the default (`control`), so **every user loses the winning variant** in the window between deleting the flag and deploying the cleanup — the exact regression the staged rollout just spent days avoiding.

So the agent opens the cleanup PR and leaves the flag alone. `agent/bin/retire.sh` deletes it only when:

1. the PR is this flag's cleanup PR and is **merged** into the deploy branch, and
2. Flagsmith's own lifecycle, rescanned against the merged branch, says **`to_remove`** — no code references left.

Claude Code also prompts a human before `retire.sh` runs.
