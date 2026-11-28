# Phase 5: cleanup PR, then retire the flag

For each `stale` flag from phase 4 (one PR per flag):

1. **Winner.** The value detect.sh reports at 100%. If it shows no winner (orphaned or too old without a decision), ask the human which branch to keep and stop.
2. **Edit.** For every reference detect.sh listed — in one Edit/Write per file:
   - Replace the flag read and the `if/else` with the **winner's branch only**. Delete the losing branch entirely.
   - Metric calls attributed to the flag (`track(uid, '<event>', '<flag>')`): keep the event, drop the flag argument. If another call already sends that same event, delete this one instead, so the event isn't sent twice.
   - Remove comments naming the flag. Keep shared helpers (`getFlag`, `track`) — other flags use them.
3. **Open the PR** (one call): `agent/bin/open-cleanup-pr.sh <flag> <winner>`. It refuses unless Flagsmith says `stale`, the kept value is the one at 100%, you are sitting exactly on `origin/main` and the flag is in the code there, no references remain, the code still parses, and the diff against `origin/main` deletes more than it adds. If it refuses, fix what it names — don't work around it.
4. **Stop.** Report the PR URL and say plainly: **the flag stays in Flagsmith until this PR merges.**

## Retire — only after merge

Deleting the flag before the code ships sends every user back to the flag's default in the window between. So deletion is last, and only via:
```
agent/bin/retire.sh <flag> <pr-number>
```
It refuses unless the PR is merged and Flagsmith's lifecycle for the merged branch is `to_remove`. Claude Code will prompt the human before it runs. Never delete a flag any other way.
