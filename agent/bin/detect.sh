#!/usr/bin/env bash
# detect.sh — find stale flags, using Flagsmith's own lifecycle model.
#
# 1. Scan the repo for references to every flag and upload the scan to Flagsmith (native code references).
# 2. Where a rule fires, apply Flagsmith's STALE system tag (the open-source build has no automatic tagger).
# 3. Read back Flagsmith's lifecycle_stage — that is the verdict: `stale` (still in code → clean up),
#    `to_remove` (code gone → safe to delete the flag). Flags tagged permanent in Flagsmith are never touched.
#
# Rules (thresholds from .env):
#   decided  — one value serves 100% of traffic and the flag is older than FLAG_STALE_AFTER_DAYS
#   orphaned — referenced nowhere under FLAG_SCAN_PATHS
#   too old  — older than FLAG_MAX_AGE_DAYS
# Usage: detect.sh [git-ref]   — scan the working tree (default) or a ref such as origin/main.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a

SCAN_REF=${1:-} python3 - <<'PY'
import json, os, re, subprocess, sys
from datetime import datetime, timezone

env = os.environ
scan_paths = env.get("FLAG_SCAN_PATHS", "demo-app").split()
stale_after = int(env.get("FLAG_STALE_AFTER_DAYS", "0"))
max_age = int(env.get("FLAG_MAX_AGE_DAYS", "90"))

def api(path, method="GET", body=None):
    cmd = ["flagsmith", "api", path, "-X", method]
    out = subprocess.run(cmd + (["--input", "-"] if body is not None else []), input=json.dumps(body) if body is not None else None,
                         capture_output=True, text=True, check=True).stdout
    return json.loads(out) if out.strip() else None

project = api("api/v1/projects/")[0]["id"]
env_id = api(f"api/v1/environments/{env['FLAGSMITH_ENVIRONMENT_KEY']}/")["id"]
stale_tag = next(t["id"] for t in api(f"api/v1/projects/{project}/tags/")["results"] if t["type"] == "STALE")
features = api(f"api/v1/projects/{project}/features/?environment={env_id}&page_size=999")["results"]
# Names reach git and the CLI as arguments: refuse anything that could be read as an option.
bad = [f["name"] for f in features if not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", f["name"])]
for name in bad:
    print(f"skipping flag with unsafe name: {name!r}", file=sys.stderr)
features = [f for f in features if f["name"] not in bad]

# 1. Code references — git grep, whole-word, tracked files only.
ref = env.get("SCAN_REF", "")
if ref:  # fail closed: a bad ref must not read as "no references" (retire.sh would then delete a live flag)
    if ref.startswith("-"):
        sys.exit(f"invalid ref: {ref}")
    subprocess.run(["git", "rev-parse", "--verify", "--quiet", ref + "^{commit}"], check=True, capture_output=True)
refs = {}
for f in features:
    r = subprocess.run(["git", "grep", "-n", "-w", "-F", "-e", f["name"], *([ref] if ref else []), "--", *scan_paths], capture_output=True, text=True)
    if r.returncode not in (0, 1):  # 1 = no match; anything else is an error
        sys.exit(f"git grep failed: {r.stderr.strip()}")
    refs[f["name"]] = [l.removeprefix(ref + ":").split(":")[:2] for l in r.stdout.splitlines()]
origin = subprocess.run(["git", "remote", "get-url", "origin"], capture_output=True, text=True).stdout.strip()
from urllib.parse import urlsplit
u = urlsplit(re.sub(r"^git@([^:]+):", r"https://\1/", origin))
# Rebuild without user:token@ or query, so credentials in the remote URL never reach Flagsmith.
repo_url = f"https://{u.hostname}{u.path.removesuffix('.git')}" if u.hostname else "https://github.com/local/repo"
revision = subprocess.run(["git", "rev-parse", ref or "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
api(f"api/v1/projects/{project}/code-references/", "POST", {
    "repository_url": repo_url, "revision": revision,
    "code_references": [{"feature_name": n, "file_path": p, "line_number": int(l)} for n, rs in refs.items() for p, l in rs],
})

# 2. Rules → STALE tag.
now = datetime.now(timezone.utc)
rows = []
for f in features:
    if f["lifecycle_stage"] == "permanent":
        continue
    age = (now - datetime.fromisoformat(f["created_date"].replace("Z", "+00:00"))).days
    state = json.loads(subprocess.run(["flagsmith", "flag", "get", "--json", "--", f["name"]], capture_output=True, text=True, check=True).stdout)
    full = [v["value"] for v in state.get("variants", []) if v["weight"] == 100]
    winner = full[0] if full else (state["value"] if state["enabled"] and all(v["weight"] == 0 for v in state.get("variants", [])) else None)
    reasons = []
    if winner is not None and age >= stale_after:
        reasons.append(f"decided: {winner!r} serves 100%")
    if not refs[f["name"]]:
        reasons.append("orphaned: no references in " + " ".join(scan_paths))
    if age >= max_age:
        reasons.append(f"too old: {age}d >= {max_age}d")
    if reasons and stale_tag not in f["tags"]:
        api(f"api/v1/projects/{project}/features/{f['id']}/", "PATCH", {"tags": f["tags"] + [stale_tag]})
    rows.append((f["name"], winner, reasons, refs[f["name"]]))

# 3. Verdict from Flagsmith, not from us.
stage = {f["name"]: f["lifecycle_stage"] for f in api(f"api/v1/projects/{project}/features/?environment={env_id}&page_size=999")["results"]}
print(f"Scanned {' '.join(scan_paths)} @ {revision[:7]} → uploaded to Flagsmith code references\n")
for name, winner, reasons, rs in rows:
    print(f"{name}: Flagsmith lifecycle = {stage[name]}")
    print(f"  winner: {winner if winner is not None else '— (no value at 100%; a human must pick)'}")
    print(f"  rules:  {'; '.join(reasons) or 'none fired'}")
    print(f"  refs:   {', '.join(p + ':' + l for p, l in rs) or 'none'}")
PY
