---
name: flag-janitor
description: Feature-flag lifecycle on this repo's self-hosted Flagsmith — turn a feature request into a multivariate flag, implement it behind the flag, roll it out 10→50→100% with human approval at every gate, detect stale flags, and open a cleanup PR that deletes the flag and the losing code. Use when asked to ship or A/B test a feature behind a flag, roll a flag out, or clean up stale flags.
allowed-tools: Bash(cat agent/lifecycle/create.md) Bash(cat agent/lifecycle/rollout.md) Bash(cat agent/lifecycle/detect.md) Bash(cat agent/lifecycle/cleanup.md) Bash(flagsmith api api/v1/projects/ --jq '.[0].id')
---

# flag-janitor

Flagsmith runs locally (`make up`). Project `flag-janitor-demo` (id !`flagsmith api api/v1/projects/ --jq '.[0].id'`), environment `Development`. Keys are in `.env`, already exported if launched via `make agent`.

Phases: 1 create → 2 implement → 3 roll out → 4 detect stale → 5 clean up. All five are below.

## Which surface for what

- **Flagsmith MCP** for authoring: `create_feature`, `create_feature_multivariate_option`.
- **`agent/bin/detect.sh`, `open-cleanup-pr.sh`, `retire.sh`** for phases 4–5.
- **`agent/bin/rollout.sh`** (wraps `@flagsmith/cli`) for every weight change. It verifies what the SDK actually serves and fails loudly if that disagrees with the target. MCP weight/state tools are denied in `.claude/settings.json` — don't look for a way around that.

## Rules

- **Never move a rollout gate without the human's explicit approval of that specific step in chat.** Silence, questions, or "looks good" about something else are not approval.
- A failing script is a stop: show its output verbatim, don't retry or work around it.
- Be economical: everything you need is here — don't explore the Flagsmith API, list projects, or re-read files you just wrote. One tool call per step where possible.

---
!`cat agent/lifecycle/create.md`

---
!`cat agent/lifecycle/rollout.md`

---
!`cat agent/lifecycle/detect.md`

---
!`cat agent/lifecycle/cleanup.md`
