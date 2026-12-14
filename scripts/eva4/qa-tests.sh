#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname "$0")/../.."
mkdir -p reports/eva4

NAME="pnk-eva4-qa-${BUILD_NUMBER:-local}-$$"
PASS="$(node -e "process.stdout.write(require('node:crypto').randomBytes(24).toString('hex'))")"

cleanup() {
  docker rm -f "$NAME" >/dev/null 2>&1 || :
}
trap cleanup EXIT

NETWORK="${EVA4_QA_DOCKER_NETWORK:-}"

if [[ -n "$NETWORK" ]]; then
  docker network inspect "$NETWORK" >/dev/null
  NET_ARGS=(--network "$NETWORK")
  DB_HOST="$NAME"
  DB_PORT=5432
else
  NET_ARGS=(-p 127.0.0.1::5432)
  DB_HOST=127.0.0.1
fi

docker run --rm -d --name "$NAME" \
  "${NET_ARGS[@]}" \
  -e POSTGRES_DB=pnk_security_qa \
  -e POSTGRES_USER=pnk_qa \
  -e "POSTGRES_PASSWORD=$PASS" \
  postgres:17-alpine >/dev/null

READY=0
for n in $(seq 1 45); do
  if docker exec "$NAME" pg_isready -h 127.0.0.1 \
    -U pnk_qa -d pnk_security_qa >/dev/null 2>&1; then
    READY=1
    break
  fi
  sleep 2
done

[[ "$READY" == 1 ]] || {
  echo "ERROR: PostgreSQL QA no inicia"
  exit 1
}

if [[ -z "$NETWORK" ]]; then
  DB_PORT="$(docker port "$NAME" 5432/tcp | head -1 | sed -E 's/.*:([0-9]+)$/\1/')"
fi

[[ "$DB_PORT" =~ ^[0-9]+$ ]]

export APP_ENV=qa NODE_ENV=test DB_SSL=disable EXPECT_DATABASE_UP=1
export DATABASE_URL="postgresql://pnk_qa:${PASS}@${DB_HOST}:${DB_PORT}/pnk_security_qa"

node database/run.js migrate
node database/run.js seed

node --test --test-reporter=junit tests/integration/*.test.js \
  > reports/eva4/integration.xml

export PLAYWRIGHT_JUNIT_OUTPUT_FILE="$PWD/reports/eva4/e2e.xml"

npx playwright test --reporter=junit

echo "OK: integracion y E2E sobre PostgreSQL QA temporal"
