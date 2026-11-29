# flag-janitor

*Self-hosted Flagsmith, plus an agent that cleans up after itself.*

A starter template for teams that want feature flags without flag debt: one command runs Flagsmith locally, and a Claude Code agent takes each flag through its whole life — create, implement, staged rollout with human approval, stale detection, and a cleanup PR that **deletes the flag and the losing code**.

**Demo video (under 3 min):** https://youtu.be/wz-XiMnqPUU

**Live examples of its output:**
- [PR #5 — Remove stale flag `free_delivery_banner`](https://github.com/Injora/flag-janitor/pull/5): the full lifecycle from the video. Requested, rolled out through three approved gates, cleaned up (+2 −12), merged, then the flag deleted from Flagsmith.
- [PR #1 — Remove stale flag `checkout_cta`, keep `urgent`](https://github.com/Injora/flag-janitor/pull/1) (+3 −9), left open to show the state before merge: the flag stays in Flagsmith until then.

## Quickstart

**Prerequisites:** Docker with Compose v2, `git`, `make`, `curl`, Python 3.11+, Node.js 22+, [uv](https://docs.astral.sh/uv/getting-started/installation/), the Flagsmith CLI (`npm install -g @flagsmith/cli`), [Claude Code](https://docs.claude.com/en/docs/claude-code), and the [GitHub CLI](https://cli.github.com) logged in (`gh auth login`) — the cleanup step opens PRs with it.

```bash
git clone https://github.com/Injora/flag-janitor && cd flag-janitor
make check   # is this machine ready? prerequisites + a timed MCP server handshake
make up      # Flagsmith + Postgres on localhost:8000, bootstrapped; keys written to .env (~4-5 min first time)
make demo    # demo shop on http://localhost:3000 — flag checkout_cta already rolling out at 50%
```

On a fresh machine the first `make check` builds the Flagsmith MCP server (~90s) and may report it was slower than Claude Code's 30s limit — run it again; `make up` also pre-builds it. Run `make check` once more after `make up` to confirm the authenticated MCP call.

In a second terminal:

```bash
make agent   # Claude Code with .env loaded and the Flagsmith MCP server configured
```

> **First `make agent`: Claude Code asks whether to use the `flagsmith` MCP server from this project's `.mcp.json`. Approve it once.** Until you do, the session waits on that prompt — it is not hung. Always launch via `make agent`, not plain `claude`: the MCP server's URL and API key come from `.env`, which `make agent` loads.

Then ask it, for example:

```
/flag-janitor Ship this: test a free-delivery banner above the product title, variant text "Free delivery by tomorrow"
/flag-janitor Find stale flags and clean them up
```

Dashboard: http://localhost:8000 — log in as `admin@example.com` with `ADMIN_PASSWORD` from `.env`. `make clean` deletes everything, including the database.

## What you get

| Phase | What the agent does | Human in the loop |
|---|---|---|
| 1. Create | Turns a plain-English request into a multivariate flag with named variants, all at 0% | — (changes nothing for users) |
| 2. Implement | Puts the code behind the flag as an explicit `if/else`, wires the metric event, commits and **pushes to `main`**: the code ships dark before any gate opens | — |
| 3. Roll out | 10% → 50% → 100%, **verifying each step against what the SDK actually serves** | **Approves every gate**, twice: in chat, and at Claude Code's permission prompt |
| 4. Detect | Finds stale flags using Flagsmith's own lifecycle state, plus a repo scan for orphans | — |
| 5. Clean up | **Opens a PR that deletes the flag check and the losing branch**, keeping the winner. Deletes the flag from Flagsmith only after that PR merges | Reviews and merges the PR; approves the deletion |

Phases 4–5 are the point: most flag tooling helps you add flags; this one removes them.

## How Flagsmith is used

Flagsmith is the system of record for every phase; the agent never keeps its own flag state.

- **Self-hosted instance.** `docker-compose.yml` runs Flagsmith (API + dashboard, image pinned to `2.295.2`) and Postgres on `127.0.0.1:8000`. `bootstrap/init.sh` is idempotent: it bootstraps the admin, organisation, project and `Development` environment, mints an **organisation API key**, enables event storage, creates the STALE system tag, and seeds the demo flag.
- **Multivariate flags are the rollout mechanism.** Staged rollout is done by moving **variant weights** (core functionality), not release pipelines (Enterprise). Each user is bucketed by identity, so a gate at 10% really serves 10% of users.
- **MCP server for authoring.** The official Flagsmith MCP server (stdio via `uvx`, pinned to the same release, configured in `.mcp.json`) creates flags and variants: `create_feature`, `create_feature_multivariate_option`. MCP tools that change weights or delete flags are **denied** in `.claude/settings.json`, so the agent can't route around the gated scripts.
- **CLI for the rollout hot loop.** `@flagsmith/cli` does every weight change and read in one call each: `flagsmith flag update <flag> --enable --weight <variant>=<pct> --yes`, `flagsmith flag get --json`, `flagsmith feature list --json`, `flagsmith feature delete`, and `flagsmith api` for the endpoints below. Why both surfaces: Claude Code's base context is ~20k tokens per turn, so cost scales with turns — one CLI call per gate beats several MCP round-trips.
- **SDK API as the source of truth for verification.** After every gate, `rollout.sh` evaluates 2000 identities through `/api/v1/identities/` and fails loudly if the served split doesn't match the target — because a write that returns 200 is not proof (see below).
- **Native lifecycle state + STALE tag.** Detection uses Flagsmith's lifecycle model (`new` → `live` → `stale` → `to_remove`). The open-source build has the model but no automatic stale tagger, so `detect.sh` applies Flagsmith's **STALE system tag** when a rule fires, and Flagsmith computes the verdict. Flags carrying a permanent tag are skipped.
- **Code references API.** `detect.sh` scans the repo and uploads the references to `/api/v1/projects/{id}/code-references/`, so Flagsmith itself knows which flags are still in code. That is what moves a flag from `stale` (still in code) to `to_remove` (code gone) — the native signal `retire.sh` requires before deleting.
- **Metric events.** The demo app sends `checkout_click` to Flagsmith's events endpoint (`/api/v1/events/`), stored in Flagsmith's own Postgres.

Division of labour: Flagsmith knows rollout state and lifecycle; only the repo knows whether code still uses a flag. The agent connects the two.

## Configuration

All in `.env` (created from `.env.example` by `make up`; every variable is commented there).

| Variable | Default | Meaning |
|---|---|---|
| `FLAG_SCAN_PATHS` | `demo-app` | Paths scanned for flag references (orphan rule + code references sent to Flagsmith) |
| `FLAG_STALE_AFTER_DAYS` | `0` | A flag where one value serves 100% is stale once at least this old. **`0` is a demo default** so the sample flag qualifies immediately — use **14** or more in a real project, so a flag that just hit 100% isn't cleaned up before it has proven itself. |
| `FLAG_MAX_AGE_DAYS` | `90` | Any flag older than this is stale, decided or not |
| `FLAG_VERIFY_CMD` | `node --check demo-app/server.js` | Must pass on the cleaned-up code before a cleanup PR opens — point it at your tests |
| `FLAG_DEPLOY_BRANCH` | `main` | `retire.sh` only deletes a flag once its cleanup PR is merged here |
| `ROLLOUT_VERIFY_SAMPLE` / `ROLLOUT_VERIFY_TOLERANCE` | `2000` / `3` | Identities evaluated after each gate, and allowed gap in points (0% and 100% must be exact) |

Stale rules: **decided** (one value serves 100%, flag older than `FLAG_STALE_AFTER_DAYS`), **orphaned** (no references under `FLAG_SCAN_PATHS`), **too old** (`FLAG_MAX_AGE_DAYS`). The "days at 100%" variant of the first rule isn't measurable on the open-source build (its audit API errors with an organisation API key), so the threshold applies to flag age.

The instance binds to `127.0.0.1` only. Flagsmith's `DJANGO_SECRET_KEY` defaults in `docker-compose.yml` are upstream's and are only acceptable because of that — change them before exposing the instance to any network.

## Token cost

The demo run (one Claude Code session, Opus 5.5, from feature request to flag deleted) used **1,111,948 tokens**: 1,105,780 input + 6,168 output over 22 model calls. 97% of the input (1,072,336) was prompt-cache reads, which bill at a tenth of the normal input price, so the price-weighted input is roughly 150–175k tokens.

Cost scales with **turns**, because every model call re-sends Claude Code's base context and the conversation so far. The design keeps turns low: MCP only for flag creation (Claude Code defers MCP tool schemas, so the 54 Flagsmith tools add ~1k tokens per turn), one script call per rollout gate, and phase docs inlined into the skill so no turn is spent reading them. For comparison, creating a single flag through MCP alone, before these choices, took 235k tokens.

To cut it further, run each phase in a fresh `make agent` session (create, then each gate, then cleanup). Nothing carries over between phases except Flagsmith and the repo, so the conversation history stops accumulating.

## Extending it

The workflow is a Claude Code skill: `agent/SKILL.md` plus one Markdown file per phase in `agent/lifecycle/`, with the side-effecting work in scripts under `agent/bin/`. To add a lifecycle step:

1. Write `agent/lifecycle/<step>.md` — what the agent does, in which order, and when it must stop and ask.
2. Put anything that changes Flagsmith or the repo in a script under `agent/bin/` that **verifies its own result** and fails loudly.
3. Inline the doc in `agent/SKILL.md` (a ``!`cat agent/lifecycle/<step>.md` `` line plus a matching `allowed-tools` entry).
4. If the script changes production state, add it to the `ask` rules in `.claude/settings.json` so Claude Code always prompts a human.

To use it on your own codebase, point `FLAG_SCAN_PATHS` and `FLAG_VERIFY_CMD` at it. See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for how the pieces call each other.

## Why the flag is deleted after the PR merges

Cleanup has two halves — remove the flag check from the code, and delete the flag from Flagsmith — and the order between them is a correctness requirement, not a preference.

Until the code without the flag check ships, the running code still asks Flagsmith for the flag. Delete the flag first and that lookup falls back to the default (`control`), so **every user loses the winning variant** in the window between deleting the flag and deploying the cleanup — the exact regression the staged rollout just spent days avoiding.

So the agent opens the cleanup PR and leaves the flag alone. `agent/bin/retire.sh` deletes it only when:

1. the PR is this flag's cleanup PR and is **merged** into the deploy branch, and
2. Flagsmith's own lifecycle, rescanned against the merged branch, says **`to_remove`** — no code references left.

Claude Code also prompts a human before `retire.sh` runs.
