#!/usr/bin/env bash
# PostgreSQL efímero para CI; jamás usa la BD comercial ni secretos de producción.
set -Eeuo pipefail
cd "$(dirname "$0")/../.."
mkdir -p reports/eva4
command -v docker >/dev/null || { echo 'Docker es obligatorio en Jenkins'; exit 1; }
command -v node >/dev/null || { echo 'Node.js 24 es obligatorio'; exit 1; }
NAME="pnk-eva4-qa-${BUILD_NUMBER:-local}-$$"
PASS="$(node -e "process.stdout.write(require('node:crypto').randomBytes(24).toString('hex'))")"
cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || :; }
trap cleanup EXIT
# Publicar puerto en loopback aleatorio para no interferir con otros proyectos.
docker run --rm -d --name "$NAME" \
  -e POSTGRES_DB=pnk_security_qa -e POSTGRES_USER=pnk_qa -e "POSTGRES_PASSWORD=$PASS" \
  -p 127.0.0.1::5432 postgres:17-alpine >/dev/null
READY=0
for n in $(seq 1 45); do
  if docker exec "$NAME" pg_isready -U pnk_qa -d pnk_security_qa >/dev/null 2>&1; then READY=1; break; fi
  sleep 2
done
[[ "$READY" == 1 ]] || { echo 'PostgreSQL QA no inicia'; exit 1; }
PORT="$(docker port "$NAME" 5432/tcp | head -1 | sed -E 's/.*:([0-9]+)$/\1/')"
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo 'No fue posible resolver el puerto de QA'; exit 1; }
export APP_ENV=qa NODE_ENV=test DB_SSL=disable EXPECT_DATABASE_UP=1
export DATABASE_URL="postgresql://pnk_qa:${PASS}@127.0.0.1:${PORT}/pnk_security_qa"
node database/run.js migrate
node database/run.js seed
node --test --test-reporter=junit tests/integration/*.test.js > reports/eva4/integration.xml
export PLAYWRIGHT_JUNIT_OUTPUT_FILE="$PWD/reports/eva4/e2e.xml"
# El agente Jenkins requiere dependencias del navegador preinstaladas.
npx playwright test --reporter=junit
printf 'OK: integración y E2E sobre PostgreSQL QA efímero\n'
