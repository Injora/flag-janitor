#!/usr/bin/env bash
# Idempotent bootstrap: wait for Flagsmith, ensure admin/org/project/environment exist,
# ensure a working org API key, and write keys into .env. Safe to run any number of times.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || cp .env.example .env
set -a; . ./.env; set +a
API="${FLAGSMITH_API_URL:-http://localhost:8000}"

set_env() { # set_env NAME VALUE — replace the NAME= line in .env
  sed -i.bak "s#^$1=.*#$1=$2#" .env && rm -f .env.bak
}

if [ -z "${ADMIN_PASSWORD:-}" ]; then
  ADMIN_PASSWORD=$(head -c 30 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-20)
  set_env ADMIN_PASSWORD "$ADMIN_PASSWORD"
fi

printf "Waiting for Flagsmith at %s " "$API"
for _ in $(seq 1 60); do curl -sf "$API/health/liveness/" >/dev/null && break; printf "."; sleep 3; done
curl -sf "$API/health/liveness/" >/dev/null || { echo; echo "ERROR: Flagsmith not healthy. Check: docker compose logs flagsmith"; exit 1; }
echo " up"

# Creates admin user, organisation, project (from docker-compose.yml env). Skips if they exist.
docker compose exec -T flagsmith flagsmith bootstrap >/dev/null 2>&1

# Keep the existing org key if it still authenticates; otherwise mint a new one.
MINT=1
if [ -n "${FLAGSMITH_ORG_API_KEY:-}" ] && \
   curl -sf -H "Authorization: Api-Key $FLAGSMITH_ORG_API_KEY" "$API/api/v1/organisations/" >/dev/null; then
  MINT=0
fi

OUT=$(docker compose exec -T -e ADMIN_EMAIL="$ADMIN_EMAIL" -e ADMIN_PASSWORD="$ADMIN_PASSWORD" -e MINT="$MINT" \
  flagsmith flagsmith shell -c '
import os
from users.models import FFAdminUser
from organisations.models import Organisation
from projects.models import Project
from environments.models import Environment
from api_keys.models import MasterAPIKey
u = FFAdminUser.objects.get(email=os.environ["ADMIN_EMAIL"].lower())
u.set_password(os.environ["ADMIN_PASSWORD"]); u.save()
org = Organisation.objects.get(name="flag-janitor")
proj = Project.objects.get(name="flag-janitor-demo", organisation=org)
env = Environment.objects.filter(project=proj, name="Development").first() or Environment.objects.create(project=proj, name="Development")
# Store SDK metric events (POST /api/v1/events/) in Flagsmith'"'"'s own Postgres.
from experimentation.models import WarehouseConnection
# Flagsmith lifecycle reads a system tag of type STALE; the open-source build never creates or applies it,
# so agent/bin/detect.sh applies it. Create it once here.
from projects.tags.models import Tag, TagType
Tag.objects.get_or_create(project=proj, label="Stale", type=TagType.STALE, is_system_tag=True, defaults={"color": "#FFAC33"})
WarehouseConnection.objects.get_or_create(environment=env, warehouse_type="postgres", defaults={"name": "Flagsmith database", "config": {"source": "flagsmith_database"}})
print("ENV_KEY=" + env.api_key)
if os.environ["MINT"] == "1":
    _, key = MasterAPIKey.objects.create_key(name="flag-janitor", organisation=org, is_admin=True)
    print("ORG_KEY=" + key)
' 2>/dev/null)

ENV_KEY=$(echo "$OUT" | sed -n 's/^ENV_KEY=//p')
[ -n "$ENV_KEY" ] || { echo "ERROR: bootstrap shell failed:"; echo "$OUT"; exit 1; }
set_env FLAGSMITH_ENVIRONMENT_KEY "$ENV_KEY"

if [ "$MINT" = 1 ]; then
  ORG_KEY=$(echo "$OUT" | sed -n 's/^ORG_KEY=//p')
  set_env FLAGSMITH_ORG_API_KEY "$ORG_KEY"
  set_env FLAGSMITH_API_KEY_localhost_8000 "$ORG_KEY"
  echo "Minted new organisation API key → .env"
else
  echo "Existing organisation API key still valid"
fi

# Seed the demo's flag "already in flight": checkout_cta, variant "urgent" at 50%. Only on first creation.
set -a; . ./.env; set +a
# (`flagsmith flag get` exits 0 even when the flag is missing, so check the feature list instead.)
if ! flagsmith feature list --json | python3 -c 'import json,sys; sys.exit(0 if any(f["name"] == "checkout_cta" for f in json.load(sys.stdin)) else 1)'; then
  flagsmith feature create checkout_cta --value control --description "Checkout button copy test" --yes >/dev/null
  flagsmith feature variant add checkout_cta --value urgent --weight 0 --yes >/dev/null
  VID=$(flagsmith feature variant list checkout_cta --json | python3 -c 'import json,sys;print(json.load(sys.stdin)[0]["id"])')
  flagsmith flag update checkout_cta --enable --weight "$VID=50" --yes >/dev/null
  echo "Seeded demo flag checkout_cta (urgent at 50%)"
fi

echo "Dashboard: $API  (login: $ADMIN_EMAIL / password from .env)"
