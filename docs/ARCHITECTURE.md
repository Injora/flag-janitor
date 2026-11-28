# Architecture

The README says what each phase does and why. This page is the wiring: who calls what, and where state lives.

## Pieces

```
make up ──► docker compose (Flagsmith 2.295.2 + Postgres, 127.0.0.1:8000)
        └─► bootstrap/init.sh ──► Django shell in the container: admin, org, project, env,
                                  org API key, events storage, STALE system tag  ──► .env
                              └─► flagsmith CLI: seed checkout_cta

make agent ──► claude (project settings only) ──► skill agent/SKILL.md
                                                  (phase docs inlined at load via !`cat`)
               ├─ MCP (stdio, uvx, .mcp.json) ─────► create_feature, create_feature_multivariate_option
               └─ Bash ─► agent/bin/*.sh ──────────► flagsmith CLI / `flagsmith api` / SDK API / git / gh

make demo ──► demo-app/server.js ──► SDK API: /api/v1/identities/ (flag per user), /api/v1/events/ (metric)
```

## Who owns which state

| State | Lives in | Written by |
|---|---|---|
| Flags, variants, weights | Flagsmith | MCP (create), `rollout.sh` (weights), `retire.sh` (delete) |
| Lifecycle stage | Flagsmith (computed) | — derived from STALE tag + code references |
| STALE tag on a flag | Flagsmith | `detect.sh` |
| Code references | Flagsmith | `detect.sh` (upload of a `git grep` scan of `FLAG_SCAN_PATHS`) |
| The flag check in code | the repo | agent edits (phase 2 adds, phase 5 removes) |
| Keys, thresholds | `.env` | `init.sh`, you |

The agent itself is stateless: every run re-reads Flagsmith and the repo.

## Scripts and their guards

| Script | Does | Refuses / fails when |
|---|---|---|
| `rollout.sh <flag> <variant> <pct>` | sets weight via CLI, then evaluates 2000 identities via the SDK | flag not in the code on `origin/FLAG_DEPLOY_BRANCH` (any gate above 0%), stage not in 0/10/50/100, a stage skipped, served split ≠ target |
| `detect.sh [ref]` | uploads code references, applies STALE tag, prints Flagsmith's lifecycle | unsafe flag name, bad git ref, git error (never reads an error as "no references") |
| `open-cleanup-pr.sh <flag> <winner>` | commits the staged edit to `cleanup/<flag>`, opens the PR | HEAD ≠ `origin/FLAG_DEPLOY_BRANCH` (unpushed or behind), flag not in the code there, not `stale` in Flagsmith, kept value ≠ value at 100%, references remain, `FLAG_VERIFY_CMD` fails, diff against `origin/FLAG_DEPLOY_BRANCH` doesn't delete code |
| `retire.sh <flag> <pr>` | deletes the flag | PR not `cleanup/<flag>`, not merged into `FLAG_DEPLOY_BRANCH`, lifecycle on that branch ≠ `to_remove` |

## Human gates (three layers)

1. **Skill** — `rollout.md` makes the agent post the gate and end its turn; only an explicit "approve" continues.
2. **Harness** — `.claude/settings.json` `ask` rules force a Claude Code permission prompt for `rollout.sh`, `retire.sh`, `flagsmith flag update` and `flagsmith feature delete`; `deny` rules remove the MCP tools that could change weights or delete flags.
3. **Review** — cleanup changes code only through a PR; nothing ships until a person merges it.

## Lifecycle of one flag in Flagsmith

```
new ──(code references uploaded)──► live ──(rule fires: STALE tag)──► stale
    ──(cleanup PR merged, rescan finds no references)──► to_remove ──(retire.sh)──► deleted
```
