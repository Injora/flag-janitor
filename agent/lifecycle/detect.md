# Phase 4: detect stale flags

Run `agent/bin/detect.sh` (one call). It:
1. scans `FLAG_SCAN_PATHS` for references to every flag and uploads them to Flagsmith as **code references**;
2. applies Flagsmith's **STALE** tag where a rule fires — *decided* (one value serves 100%, flag older than `FLAG_STALE_AFTER_DAYS`), *orphaned* (no references), *too old* (`FLAG_MAX_AGE_DAYS`);
3. prints **Flagsmith's own lifecycle stage** per flag. That is the verdict:

| Flagsmith lifecycle | Meaning | Next |
|---|---|---|
| `stale` | done, still in code | clean up (phase 5) |
| `to_remove` | done, no code references | already cleaned — retire the flag once its PR is merged |
| `live` / `new` / `permanent` | not stale | leave it |

Report the stale flags with winner and references in a short table. Don't re-derive staleness yourself — the division of labour is: Flagsmith knows rollout state and lifecycle; only the repo knows whether code still uses the flag.
