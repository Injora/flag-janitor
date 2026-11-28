# flag-janitor — working rules

- Flag lifecycle work: use the `flag-janitor` skill (`agent/SKILL.md`).
- Never invent a command. Unsure of MCP/CLI syntax → `--help` or docs, then work from real output.
- Verify before building on an assumption: instance up, agent authenticated, flag exists.
- Never commit secrets: no `.env`, no API keys. The repo is public.
- Verified Flagsmith facts and traps live in `PLAN.md` §3 — read before changing compose, bootstrap or weight handling.
