#!/usr/bin/env bash
# open-cleanup-pr.sh <flag> <winner> [--human-picked]
# Run AFTER the agent has edited the code to remove the flag (keeping <winner>'s branch).
# Verifies the edit instead of trusting it, then opens the PR. Does NOT touch the flag in Flagsmith:
# the flag must keep serving <winner> until this PR is merged and deployed — see retire.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a

FLAG=$1 WINNER=$2 PICKED=${3:-}
die() { echo "CLEANUP REFUSED: $*" >&2; exit 1; }
[[ "$FLAG" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || die "unsafe flag name: $FLAG"

# Flagsmith must agree the flag is stale, and if a value serves 100% it must be the winner we kept.
STATE=$(flagsmith flag get --json -- "$FLAG") || die "flag $FLAG not found in Flagsmith"
PROJECT=$(flagsmith api api/v1/projects/ --jq '.[0].id')
ENV_ID=$(flagsmith api "api/v1/environments/$FLAGSMITH_ENVIRONMENT_KEY/" --jq .id)
STAGE=$(flagsmith api "api/v1/projects/$PROJECT/features/?environment=$ENV_ID&page_size=999" --jq ".results[] | select(.name == \"$FLAG\") | .lifecycle_stage")
[ "$STAGE" = stale ] || die "Flagsmith lifecycle for $FLAG is '$STAGE', not 'stale' — run agent/bin/detect.sh first"
# Same winner rule as detect.sh: a variant at 100%, or the control value when enabled with every variant at 0%.
FULL=$(echo "$STATE" | python3 -c '
import json, sys
d = json.load(sys.stdin); v = d.get("variants", [])
w = [x["value"] for x in v if x["weight"] == 100]
print(w[0] if w else (d["value"] if d["enabled"] and all(x["weight"] == 0 for x in v) else ""))')
if [ -n "$FULL" ]; then [ "$FULL" = "$WINNER" ] || die "Flagsmith serves '$FULL' to 100%, but you kept '$WINNER'"
else [ "$PICKED" = --human-picked ] || die "no value serves 100%; the human must pick the winner (then pass --human-picked)"; fi

# The PR's diff is against origin/$BASE, so check against that — not local state. The cleanup must sit
# directly on what origin/$BASE has, and the flag must be there: otherwise the PR carries unpushed commits
# (e.g. the one that added the flag) and GitHub shows something other than a cleanup.
BASE=${FLAG_DEPLOY_BRANCH:-main}
git fetch -q origin "$BASE"
[ "$(git rev-parse HEAD)" = "$(git rev-parse "origin/$BASE")" ] || die "HEAD is not origin/$BASE ($(git rev-list --count "origin/$BASE..HEAD") unpushed, $(git rev-list --count "HEAD..origin/$BASE") behind) — the PR would not be just this cleanup"
git grep -q -w -F -e "$FLAG" "origin/$BASE" -- $FLAG_SCAN_PATHS || die "$FLAG is not in the code on origin/$BASE — the flag-adding commit never landed there (push phase 2 first)"

# Check exactly what will be committed: stage the scan paths, refuse anything else that differs from origin/$BASE.
git add -A -- $FLAG_SCAN_PATHS
OUTSIDE=$(git diff --cached --name-only "origin/$BASE" -- . $(printf ":(exclude)%s " $FLAG_SCAN_PATHS))
[ -z "$OUTSIDE" ] || die "staged changes outside $FLAG_SCAN_PATHS: $OUTSIDE"
# The edit must remove every reference, still parse, and delete more than it adds.
LEFT=$(git grep --cached -n -w -F -e "$FLAG" -- $FLAG_SCAN_PATHS || true)
[ -z "$LEFT" ] || die "references to $FLAG remain:"$'\n'"$LEFT"
eval "${FLAG_VERIFY_CMD:-node --check demo-app/server.js}" || die "verify command failed: ${FLAG_VERIFY_CMD:-node --check demo-app/server.js}"
read -r ADDED DELETED < <(git diff --cached --numstat "origin/$BASE" -- $FLAG_SCAN_PATHS | awk '{a+=$1; d+=$2} END {print a+0, d+0}')
[ "$DELETED" -gt 0 ] || die "no changes under $FLAG_SCAN_PATHS"
[ "$DELETED" -gt "$ADDED" ] || die "diff against origin/$BASE adds $ADDED lines and deletes $DELETED — a flag cleanup should delete code"

ORIG=$(git rev-parse --abbrev-ref HEAD)
BRANCH="cleanup/$FLAG"
git switch -c "$BRANCH"
git commit -q -m "Remove stale flag $FLAG, keep '$WINNER'"
git push -q -u origin "$BRANCH"

gh pr create --base "$BASE" --head "$BRANCH" --title "Remove stale flag \`$FLAG\` — keep \`$WINNER\`" --body "$(cat <<EOF
## Why

\`$FLAG\` is finished: Flagsmith's lifecycle marks it **stale**, and \`$WINNER\` has been serving 100% of traffic. The conditional now always takes one branch, so the other branch is dead code and the flag check is pure overhead.

## What this does

- Removes the \`$FLAG\` check and the losing branch; \`$WINNER\` becomes the only code path.
- Net **-$((DELETED - ADDED)) lines** ($DELETED deleted, $ADDED added).
- Verified before opening: no references to \`$FLAG\` remain under \`$FLAG_SCAN_PATHS\`; \`${FLAG_VERIFY_CMD:-node --check demo-app/server.js}\` passes.

## The flag stays in Flagsmith until this merges

Deleting the flag first would send every user back to the flag's default (\`control\`) until this code ships. After merge and deploy, retire it:

\`\`\`
agent/bin/retire.sh $FLAG <this PR number>
\`\`\`

It refuses unless this PR is merged and the merged branch has no references left.

_Opened by the flag-janitor agent._
EOF
)"
git switch -q "$ORIG"
