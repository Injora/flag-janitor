#!/usr/bin/env bash
# retire.sh <flag> <pr-number>
# Delete a flag from Flagsmith — the LAST step of cleanup, and only once its cleanup PR has merged.
#
# ORDER IS A CORRECTNESS REQUIREMENT: until the code without the flag check ships, that code still asks
# Flagsmith for the flag. Delete the flag first and every user falls back to the default (`control`) in the
# window between — the exact regression the rollout just finished avoiding. So this script refuses unless:
#   1. the PR is merged, and
#   2. the merged base branch has no references left, confirmed by Flagsmith's own lifecycle (`to_remove`).
# (Merged ≠ deployed: if you deploy separately, run this after the deploy.)
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a

FLAG=$1 PR=$2
die() { echo "RETIRE REFUSED: $*" >&2; exit 1; }
[[ "$FLAG" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ ]] || die "unsafe flag name: $FLAG"
[[ "$PR" =~ ^[0-9]+$ ]] || die "PR must be a number in this repo"
BASE=${FLAG_DEPLOY_BRANCH:-main}

# The PR must be this flag's cleanup PR, merged into the branch that ships.
read -r STATE HEAD PRBASE < <(gh pr view "$PR" --json state,headRefName,baseRefName --jq '.state + " " + .headRefName + " " + .baseRefName') || die "cannot read PR #$PR"
[ "$HEAD" = "cleanup/$FLAG" ] || die "PR #$PR is $HEAD, not the cleanup PR for $FLAG"
[ "$PRBASE" = "$BASE" ] || die "PR #$PR targets $PRBASE, not the deploy branch $BASE"
[ "$STATE" = MERGED ] || die "PR #$PR is $STATE, not MERGED. The flag stays in Flagsmith until the code without it ships."

git fetch -q origin "$BASE"
agent/bin/detect.sh "origin/$BASE" >/dev/null   # rescan the merged code and upload it to Flagsmith
PROJECT=$(flagsmith api api/v1/projects/ --jq '.[0].id')
ENV_ID=$(flagsmith api "api/v1/environments/$FLAGSMITH_ENVIRONMENT_KEY/" --jq .id)
STAGE=$(flagsmith api "api/v1/projects/$PROJECT/features/?environment=$ENV_ID&page_size=999" --jq ".results[] | select(.name == \"$FLAG\") | .lifecycle_stage")
[ -n "$STAGE" ] || die "$FLAG not found in Flagsmith (already retired?)"
[ "$STAGE" = to_remove ] || die "Flagsmith lifecycle for $FLAG on origin/$BASE is '$STAGE', not 'to_remove' — references remain"

flagsmith feature delete --yes -- "$FLAG"
echo "Retired $FLAG: PR #$PR merged, no references on origin/$BASE, deleted from Flagsmith."
