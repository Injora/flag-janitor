# flag-janitor

*Self-hosted Flagsmith, plus an agent that cleans up after itself.*

> Full README in progress — quickstart, Flagsmith usage and configuration land here next.

## Why the flag is deleted after the PR merges

Cleanup has two halves — remove the flag check from the code, and delete the flag from Flagsmith — and the order between them is a correctness requirement, not a preference.

Until the code without the flag check ships, the running code still asks Flagsmith for the flag. Delete the flag first and that lookup fails over to the default (`control`), so **every user loses the winning variant** in the window between deleting the flag and deploying the cleanup — the exact regression the staged rollout just spent days avoiding.

So the agent opens the cleanup PR and leaves the flag alone. `agent/bin/retire.sh` deletes it only when:

1. the PR is this flag's cleanup PR and is **merged** into the deploy branch, and
2. Flagsmith's own lifecycle, rescanned against the merged branch, says **`to_remove`** — no code references left.

Claude Code also prompts a human before `retire.sh` runs.
