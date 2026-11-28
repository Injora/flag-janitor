#!/usr/bin/env bash
# rollout.sh <feature> <variant-value> <percent>
# Move one rollout gate: set the variant's weight, then verify what the SDK actually serves.
# Allowed stages: 0 (rollback) → 10 → 50 → 100. Refuses to skip a stage.
# Never trusts the write's 200: a write that "succeeds" but doesn't change evaluation fails loudly.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a

FEATURE=$1 VARIANT=$2 TARGET=$3
STAGES=(0 10 50 100)
SAMPLE=${ROLLOUT_VERIFY_SAMPLE:-2000}    # identities evaluated to check the split
TOLERANCE=${ROLLOUT_VERIFY_TOLERANCE:-3} # allowed gap in percentage points, ~2.7σ at n=2000 (0% and 100% must be exact)

die() { echo "ROLLOUT FAILED: $*" >&2; exit 1; }

FLAG=$(flagsmith flag get "$FEATURE" --json) || die "cannot read flag $FEATURE"
read -r VID CURRENT < <(echo "$FLAG" | python3 -c '
import json, sys
v = [x for x in json.load(sys.stdin)["variants"] if x["value"] == sys.argv[1]]
print(v[0]["id"], int(v[0]["weight"])) if v else sys.exit(1)' "$VARIANT") || die "variant \"$VARIANT\" not found on $FEATURE"

idx() { for i in "${!STAGES[@]}"; do [ "${STAGES[$i]}" = "$1" ] && echo "$i" && return; done; echo -1; }
TI=$(idx "$TARGET"); CI=$(idx "$CURRENT")
[ "$TI" -ge 0 ] || die "target $TARGET% is not a stage (${STAGES[*]})"
[ "$TARGET" = 0 ] || [ "$TI" -le $((CI + 1)) ] || die "cannot jump $CURRENT% → $TARGET%; next stage is ${STAGES[$((CI + 1))]}%"

# Code behind a flag ships before rollout: serving the variant only means something once origin has the
# branch that reads it. Checked against origin, not the local checkout. Rollback (0) is always allowed.
BASE=${FLAG_DEPLOY_BRANCH:-main}
if [ "$TARGET" != 0 ]; then
  git fetch -q origin "$BASE" || die "cannot fetch origin/$BASE"
  git grep -q -w -F -e "$FEATURE" "origin/$BASE" -- $FLAG_SCAN_PATHS \
    || die "$FEATURE is not in the code on origin/$BASE — push the flag-adding commit (phase 2) before any gate"
fi

echo "Gate: $FEATURE \"$VARIANT\" $CURRENT% → $TARGET%"
flagsmith flag update "$FEATURE" --enable --weight "$VID=$TARGET" --yes >/dev/null

# Verify against evaluation, not the write response. Identifiers are fixed, so the check is deterministic.
python3 - "$FEATURE" "$VARIANT" "$TARGET" "$SAMPLE" "$TOLERANCE" <<'PY' || die "SDK does not serve what was written (see above)"
import json, os, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
feature, variant, target, n, tol = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), float(sys.argv[5])

def serves_variant(i):
    req = urllib.request.Request(f"{os.environ['FLAGSMITH_API_URL']}/api/v1/identities/?identifier=rollout-verify-{i}",
                                 headers={"X-Environment-Key": os.environ["FLAGSMITH_ENVIRONMENT_KEY"]})
    flags = json.load(urllib.request.urlopen(req, timeout=10))["flags"]
    return any(f["feature"]["name"] == feature and f["enabled"] and f["feature_state_value"] == variant for f in flags)

with ThreadPoolExecutor(16) as pool:
    served = sum(pool.map(serves_variant, range(1, n + 1)))
observed = 100 * served / n
print(f'Verified: SDK serves "{variant}" to {served}/{n} identities ({observed:.1f}%), target {target}%')
exact = target in (0, 100)
sys.exit(0 if (served == n * target // 100 if exact else abs(observed - target) <= tol) else 1)
PY
echo "OK"
