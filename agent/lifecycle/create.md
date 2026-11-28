# Phases 1–2: create the flag, implement behind it

## 1. Create

From the request, derive in one line and show the human:
- **flag name** — `snake_case`, 1–3 words (e.g. `checkout_cta`)
- **control** — the current behaviour's value (usually `control`)
- **variant(s)** — short `kebab-case` values for the new behaviour

Then, with the Flagsmith MCP tools (project id is at the top of this skill):
1. `create_feature` — name, `initial_value` = control, `description` = the request in one sentence.
2. `create_feature_multivariate_option` once per variant — string value, default percentage allocation **0**.

A new flag is off and every variant is at 0%, so creating it changes nothing for users. No approval needed for this step.

## 2. Implement

In the code that owns the behaviour (the demo is `demo-app/server.js`):
- Read the flag with the existing helper: `const x = await getFlag(uid, '<flag>');`
- Branch with an explicit `if (x === '<variant>') { new } else { current }`. **Leave the current behaviour untouched in the `else`** — cleanup later deletes whichever branch loses, so keep both branches self-contained.
- Wire the success metric: `track(uid, '<event>', '<flag>')` on the action that measures it (reuse an existing event route if one fits).

Make all edits to a file in one Edit/Write. `make demo` runs with `node --watch`, so the app on :3000 reloads itself — never start another server. Verify in one call that it still serves control (`curl -s localhost:3000/`), because the flag is at 0%. Then one call: `git add -A && git commit -m "Add <flag> behind flag (0% rollout)" && git push origin HEAD:main`.

**The flag-adding commit ships to `main` before any gate.** That is what a flag is for: the code goes out dark, and the gates turn it on. `rollout.sh` refuses every gate above 0% until `origin/main` reads the flag, and the cleanup PR is diffed against `origin/main`. If the commit stays local, the PR would also carry the commit that added the flag, and its diff would show an addition rather than a cleanup.
