# Phases 1–2: create the flag, implement behind it

## 1. Create

From the request, derive in one line and show the human:
- **flag name** — `snake_case`, 1–3 words (e.g. `checkout_cta`)
- **control** — the current behaviour's value (usually `control`)
- **variant(s)** — short `kebab-case` values for the new behaviour

Then, with the Flagsmith MCP tools (project `flag-janitor-demo`; find its id with one `list_projects_in_organization` call if you don't have it):
1. `create_feature` — name, `initial_value` = control, `description` = the request in one sentence.
2. `create_feature_multivariate_option` once per variant — string value, default percentage allocation **0**.

A new flag is off and every variant is at 0%, so creating it changes nothing for users. No approval needed for this step.

## 2. Implement

In the code that owns the behaviour (the demo is `demo-app/server.js`):
- Read the flag with the existing helper: `const x = await getFlag(uid, '<flag>');`
- Branch with an explicit `if (x === '<variant>') { new } else { current }`. **Leave the current behaviour untouched in the `else`** — cleanup later deletes whichever branch loses, so keep both branches self-contained.
- Wire the success metric: `track(uid, '<event>', '<flag>')` on the action that measures it (reuse an existing event route if one fits).

Verify in one call: the app still serves control (`curl -s localhost:3000/`), because the flag is at 0%. Commit: `Add <flag> behind flag (0% rollout)`.

Next: `lifecycle/rollout.md`.
