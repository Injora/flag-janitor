# flag-janitor — build plan

**Drop this at the repo root as `PLAN.md`. Read it fully before writing any code.**

---

## 0. Situation

- **Now:** Saturday 28 November 2026, ~10:30 IST.
- **Hard deadline:** Sunday 29 November, **20:00 IST**. Late submissions are not accepted.
- **Target submission:** Sunday **17:30 IST**. The remaining 2.5 hours are deliberate slack, not buffer to spend.
- **Nothing is built yet.** This plan is scoped for ~26 working hours including sleep, not for the ideal version of this project.
- **Solo builder.**

**This plan is ruthless about scope on purpose.** The thing that wins is a working cold start plus a cleanup PR that deletes code. Everything else is negotiable. When behind, cut from the Cut List in §8 — do not improvise cuts.

---

## 1. What we are building

**`flag-janitor`** — a self-hosted Flagsmith starter template with an agent that manages the full feature-flag lifecycle, *including deleting its own flags when they go stale*.

```
git clone <repo> && cd flag-janitor
make up        # Flagsmith + Postgres running locally, project bootstrapped
make demo      # demo app on :3000, one flag already in flight
# then point Claude Code at the repo and ask it to ship a feature
```

The agent handles five phases:

1. **Create** — plain-English feature request → multivariate flag with named variants
2. **Implement** — code behind the flag, metric event wired
3. **Roll out** — shift variant weights 10% → 50% → 100%, human approval at each gate
4. **Detect** — find stale flags (fully rolled out, aged out, orphaned, or decided)
5. **Clean up** — open a PR deleting the flag *and* the dead branch, keeping the winner

**Phases 4 and 5 are the differentiator.** Most entries will build 1–3. The deletion PR is the demo moment and the thing that makes this read as a real developer tool rather than a hackathon toy. Protect the time for it.

---

## 2. Tracks and what each one is judged on

Submitting to **Track 03 and Track 04** (the submission form uses checkboxes and says "pick every track your project is entering").

The form asks a specific question per track. Build so these have good answers:

- **Track 03:** "How do you run Flagsmith (Docker, Kubernetes, something else)? What did you build around it: an integration, a plugin, a dashboard or a template? How would another developer reuse it?"
- **Track 04:** "Which workflow does it take from start to finish, and which CLI commands does it use? How does it stay safe around production changes? Which agent and model did you test it with?" — **plus a token count for the demo run; token efficiency is judged.**

Read those two questions again before each build block. They are the rubric.

General criteria across tracks: use of Flagsmith (is it central, do flags do real work), impact, creativity, and the demo video.

---

## 3. Verified facts — do not re-derive, do not guess

These were confirmed against the docs and with Flagsmith staff. Treat them as given.

### MCP server (primary surface)

- Official, documented at `https://docs.flagsmith.com/integrating-with-flagsmith/mcp-server`
- ~50 core tools: features, multivariate options, segments, environments, versions, feature states, experiments (beta), metrics (beta), projects
- **`create_feature`** and **`create_feature_multivariate_option`** do flag creation — this is the main surface for phases 1 and 3
- Works self-hosted: run the MCP server as part of your deployment, use your own base URL instead of `https://mcp.flagsmith.com`
- Auth for headless/agent use: organisation API key in the `Authorization` header with the `Api-Key ` prefix
- Can also run locally over stdio with `uvx` (needs an API key)

### CLI (secondary surface)

- **Use `@flagsmith/cli`** (npm) or `brew install Flagsmith/tap/flagsmith`.
- **Do NOT use `flagsmith-cli`** on npm. That is the legacy package; it only fetches flags to a file. Installing it and discovering it cannot create a feature is the single most expensive mistake available this weekend.
- Confirmed working against self-hosted, pattern from Flagsmith staff:

```bash
export FLAGSMITH_API_URL=http://localhost:8000
export FLAGSMITH_API_KEY_localhost_8000=<org_api_key>
flagsmith init
flagsmith flag list
```

Note the host-scoped env var name: `FLAGSMITH_API_KEY_` + host with dots and colons replaced. Getting this wrong produces silent auth failures.

### Self-hosting Flagsmith

```bash
curl -o docker-compose.yml https://raw.githubusercontent.com/Flagsmith/flagsmith/main/docker-compose.yml
docker compose -f docker-compose.yml up
```

- Dashboard and API together on **port 8000**
- ~~Bootstraps an admin user, organisation and project automatically~~ **Corrected in Block A — wrong for the stock compose:**
  - Admin/org/project are only created when `ALLOW_ADMIN_INITIATION_VIA_CLI=true` (default `false`), **and** `flagsmith bootstrap` is run explicitly — `serve` does not run it. Our `docker-compose.yml` sets the env vars; `bootstrap/init.sh` runs `flagsmith bootstrap`. Do not remove either.
  - The admin is created **without a password** (bootstrap prints a reset link). `init.sh` sets it from `ADMIN_PASSWORD` (random if blank).
  - Bootstrap creates **no environment**. `init.sh` creates `Development` and writes its client key to `.env`.
  - No org API key is created. `init.sh` mints one (`MasterAPIKey`) and writes it to `.env`.
- Extra superuser: `docker compose exec flagsmith flagsmith createsuperuser`
- **Setting variant weights (verified Block B):** `PATCH /api/v1/environments/{key}/featurestates/{id}/` returns 200 but **silently ignores** `multivariate_feature_state_values`. What works: `PUT /api/v1/features/featurestates/{id}/` with the full object — `id, feature, environment, enabled, feature_state_value: {"type":"unicode","string_value":...}, multivariate_feature_state_values: [{id, multivariate_feature_option, percentage_allocation}]`. Block C must verify whichever MCP tool/CLI command it uses actually changes the weight (check the SDK `/api/v1/identities/` response, not the write response).
- **`flagsmith flag get <missing>` exits 0** (prints an error). Never use its exit code as an existence check; parse `flagsmith feature list --json`.
- `FEATURE_EVALUATION_CACHE_SECONDS` defaults to 60; our compose sets 0 so gate changes are visible immediately.
- Metric events: `POST /api/v1/events/` (env key) requires a `postgres` warehouse connection with config `{"source":"flagsmith_database"}`; `init.sh` creates it.
- **MCP server via uvx: first build takes ~90s, Claude Code's MCP startup timeout is 30s.** A cold machine fails the first run unless the uvx cache is pre-warmed (`make up` does this). Pinned to `@v2.295.2` to match the Flagsmith image.

### Known limits — design around these

- **Staged rollouts via release pipelines are an Enterprise feature.** `add_feature_to_release_pipeline` and friends need a paid plan. **Do not build the approval gates on release pipelines.** Implement staged rollout by adjusting **multivariate variant weights**, which is core functionality.
- **Open-source edition allows one seat per organisation.** Teammate invites are rejected. Irrelevant for a solo build, but do not design anything requiring a second real user account.

---

## 4. Repo

**Name:** `flag-janitor`

**Tagline:** *Self-hosted Flagsmith, plus an agent that cleans up after itself.*

```
flag-janitor/
├─ README.md             # half the deliverable — see §6
├─ PLAN.md               # this file
├─ CLAUDE.md             # §9, working rules for every session
├─ Makefile              # up / demo / agent / clean
├─ docker-compose.yml    # Flagsmith + Postgres, PINNED tags
├─ .env.example          # every var, commented, no secrets
├─ .gitignore            # .env in the FIRST commit
├─ bootstrap/
│  └─ init.sh            # idempotent: wait for health, create project+env, mint key
├─ agent/
│  ├─ SKILL.md           # the lifecycle workflow
│  └─ lifecycle/
│     ├─ create.md       # request → multivariate flag
│     ├─ rollout.md      # variant weights + approval gates
│     ├─ detect.md       # staleness rules
│     └─ cleanup.md      # the deletion PR
├─ demo-app/             # TINY. one page, two variants, one event.
└─ docs/
   └─ ARCHITECTURE.md    # how it fits together
```

Non-negotiables:

- **Pin image tags.** Not `latest`. A template that breaks on an upstream push is not reusable, and reusability is the Track 03 criterion.
- **`.gitignore` with `.env` goes in the first commit.** The repo is public from the start. A key in history is a key you have to rotate.
- **`bootstrap/init.sh` must be idempotent.** Running it twice must not duplicate or fail.
- **`.env.example` is documentation.** Comment every variable with what it is and where to get it.

---

## 5. Build order

Each block has an exit criterion. **Do not start the next block until the current one's exit criterion is met.** If a block overruns by more than 45 minutes, go to the Cut List.

### Saturday

**Block A · 10:30–12:30 · Infrastructure**

- Repo created, public, `.gitignore` with `.env` in commit one
- `docker compose up` → Flagsmith reachable on :8000, dashboard loads
- Find the bootstrapped org/project, mint an organisation API key
- MCP server connected to Claude Code against the **local** instance
- Create one multivariate flag through MCP, confirm it in the dashboard
- Install `@flagsmith/cli`, authenticate it against local, `flagsmith flag list` returns

> **Exit:** a multivariate flag created through MCP, visible in your local dashboard. Both MCP and CLI authenticated.

**Block B · 12:30–15:00 · Demo app (the prop)**

Deliberately minimal. One page, two button variants behind the multivariate flag, one tracked event. Plain Express + static HTML is fine. **Timebox hard — this is not judged.**

- `make demo` serves it on :3000
- Variant served according to the flag
- Clicking the button fires the metric event

> **Exit:** flipping variant weights in Flagsmith changes what the app serves.

**Block C · 15:00–18:30 · Lifecycle phases 1–3**

**Decide first (token efficiency, judged by Track 04):** Block A's single MCP flag creation cost ~235k input tokens over 7 turns, mostly ~50 tool schemas loaded every turn. Before locking the workflow, check whether the MCP server or Claude Code config can expose only the ~6 tools needed (create feature, create MV option, list, update feature state, publish version, delete). If not: CLI for routine ops, MCP only where it's genuinely better. The token count in the form must come from a deliberately optimized run.

Write `agent/SKILL.md`, `create.md`, `rollout.md`. The agent:

1. Parses a feature request into a flag name and named variants
2. Creates the multivariate flag via MCP
3. Writes the code behind the flag and wires the metric event
4. Advances rollout by **variant weights** 10% → 50% → 100%, **stopping for explicit human approval before each increase**

**The approval gate is not decorative.** An agent that silently ramps to 100% is exactly what engineering teams fear. Make the pause visible and the confirmation explicit — it directly answers Track 04's "how does it stay safe around production changes?"

> **Exit:** one command takes a written feature request to a fully rolled-out flag, with you approving each gate.

**Block D · 18:30–22:00 · THE DIFFERENTIATOR**

This block wins the track. Do not let earlier blocks eat it.

`detect.md` — mark a flag stale when any rule fires:
- Rolled out at 100% for more than N days
- One variant has taken all traffic
- Referenced nowhere in the codebase (orphaned)
- Older than a configured maximum age

Thresholds configurable in `.env.example`. Hard-coded values are not reusable.

`cleanup.md` — for a stale flag, the agent:
1. Finds every reference to the flag in the codebase
2. Removes the conditional, keeping the winning branch, deleting the dead one
3. Opens a PR whose diff **deletes code**, titled and described so a reviewer understands why
4. Archives/deletes the flag in Flagsmith **only after the PR merges**

**Order is a correctness issue, not a preference.** Deleting the flag before the code ships means every user falls back to the default in the window between. Delete the flag last, and say so in the README — it shows the problem was understood rather than pattern-matched.

> **Exit:** against a repo with a stale flag, the agent opens a real PR removing both the flag check and the losing branch.

**Then sleep.** A tired Sunday wrecks the cold-start test, which is what Track 03 is actually judged on.

### Sunday

| Time (IST) | Block |
| --- | --- |
| 09:00–10:30 | **Cold start.** `docker compose down -v`, delete local config, clone fresh into a new directory, run the quickstart exactly as written. Every failure is a bug in the deliverable. |
| 10:30–12:30 | Fix what the cold start surfaced. Run it clean a second time. |
| 12:30–14:00 | README (§6) + `docs/ARCHITECTURE.md` |
| 14:00–16:00 | Record the demo video (§7) |
| 16:00–17:30 | Submission form answers (§2), capture token count, final commit, fresh clone one last time |
| **17:30** | **Submit** |
| 20:00 | Deadline |

**The cold-start test is the highest-value block of the whole build.** Track 03 is judged on being easy for others to reuse. A template that only runs on your machine fails that no matter how good the agent is. Do it before the README, because it tells you what the README must say.

---

## 6. README structure

Required: setup steps, and an explanation of how Flagsmith was used. For a starter template the README is half the product:

1. **One sentence** — what this is and who it's for
2. **Quickstart** — exact commands, copy-pasteable, nothing assumed
3. **What you get** — the five lifecycle phases, with the cleanup PR called out
4. **How Flagsmith is used** — self-hosted instance, MCP server, CLI, multivariate flags, approval gates. *Required section; be specific.*
5. **Configuration** — every staleness rule and threshold
6. **Extending it** — how someone adds their own lifecycle step
7. **Why the flag is deleted after the PR merges** — short, shows depth

---

## 7. Demo video

Under 3 minutes. YouTube or Loom, public or unlisted. **Check the link in a private browser window before submitting.**

- **0:00–0:20 — the problem.** Flag debt. Dead code behind flags nobody dares delete.
- **0:20–0:50 — cold start.** Clone, one command, Flagsmith running locally. Show it booting.
- **0:50–1:40 — the lifecycle.** Feature request in, flag created, staged rollout, you approving each gate.
- **1:40–2:30 — the payoff.** Stale flag detected, PR opened. **Show the diff. Red lines. Code being deleted.**
- **2:30–2:50 — reuse.** Point at the README, say how someone adapts it.

Record the end-to-end run *before* narrating, so you are not debugging live on camera. **Capture the token count from this run** — Track 04 needs it.

---

## 8. Cut list — in this order

When behind, cut from the top. Do not invent cuts.

1. Staleness rules beyond the first one. One working rule plus a real PR beats four rules and no PR.
2. The demo app's styling. Unstyled HTML is fine.
3. `docs/ARCHITECTURE.md` — fold the essentials into the README.
4. Rollout gates beyond a single 50% → 100% step.
5. CLI integration, if MCP is working. Keep one surface.
6. **Never cut:** the cold-start test, the cleanup PR, the README's "How Flagsmith is used" section, the video.

**Hard rule:** if by Saturday 22:00 the cleanup PR does not work, stop building and spend Sunday making phases 1–3 immaculate instead. A polished partial tool beats a broken complete one.

---

## 9. Working rules (also put these in `CLAUDE.md`)

- **Never invent a command.** If exact MCP tool or CLI syntax is unknown, read the docs or run `--help` and work from real output. A plausible-looking command that does not exist costs more than asking.
- **Verify before building on an assumption.** Confirm the instance is up, the agent is authenticated, and the flag exists before writing code that depends on any of them.
- **Commit at every working state**, with messages describing what now works.
- **Never commit secrets.** No `.env`, no API keys, not even temporarily, not even on a branch. The repo is public.
- **Respect the timebox.** When a block's exit criterion is met, stop and move on. Polish is the enemy this weekend.
- **Keep the demo app boring.** If a change makes the app nicer without making the agent better, don't.
- **Report blockers immediately** and name the cut, rather than silently working around a broken step for an hour.
- **Write for a stranger** running this at 2am during judging.
- **Be able to explain the code.** AI assistants are allowed, but the rules require you to understand what you submit. Be ready to answer: why the flag is deleted after the PR merges, how staleness is determined, where the human gate sits.

---

## 10. Submission checklist

- [ ] Public GitHub repo — verify in a logged-out window
- [ ] README with setup steps
- [ ] README section on how Flagsmith was used
- [ ] Demo video under 3 min, link checked in a private window
- [ ] **Track 03 and Track 04** both checked
- [ ] "Which parts of Flagsmith did you use?" — Feature flags, Flagsmith MCP server, Self-hosted Flagsmith, and CLI/API if used
- [ ] Track 03 answer: how you run it, what you built around it, how others reuse it
- [ ] Track 04 answer: the workflow, the commands, the safety story, agent + model tested with
- [ ] Track 04 token count recorded from the demo run
- [ ] No `.env` or key anywhere in git history
- [ ] Flagsmith starred on GitHub (random AirPods draw)
- [ ] Submitted by 17:30 IST
