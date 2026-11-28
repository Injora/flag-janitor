# Phase 3: staged rollout with human gates

Stages: **10% → 50% → 100%** of traffic to the variant. Rollback is `0`.

For each stage:

1. **Ask, then stop.** Post exactly:
   > **Gate N/3** — move `<flag>` variant `<variant>` from X% to Y% of users in Development. Reply **approve** to proceed.

   End your turn. Do nothing else until the human answers.

2. **Only on explicit approval of this gate** ("approve", "yes", "go"), run:
   ```
   agent/bin/rollout.sh <flag> <variant> <Y>
   ```
   Claude Code will also show a permission prompt for this command — that is the second, harness-level confirmation. Anything other than approval (a question, "wait", silence) means do not run it.

3. **Report** the script's `Verified:` line — the share of real SDK evaluations now getting the variant. Then ask for the next gate.

## If the script fails

It exits non-zero when the flag is not yet in the code on `origin/main` (phase 2 wasn't pushed), the stage is invalid, a stage is skipped, or **the SDK does not serve what was written** (a write can return 200 and change nothing). Stop, show the output verbatim, and offer rollback: `agent/bin/rollout.sh <flag> <variant> 0` — which also needs approval.

## Done

At 100% the variant has won and the flag is now dead weight: the conditional always takes one branch. Tell the human it is a cleanup candidate (phases 4–5).
