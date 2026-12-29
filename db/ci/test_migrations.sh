#!/usr/bin/env bash
# Tests the Flyway migrations against a temporary PostgreSQL with the image of the cluster (2.6).
# Usage: test_migrations.sh <migrations> [<migrations of the base branch>]
# With a base folder, its migrations run first, like on the running database,
# so changed or out-of-order migrations fail like they would on the cluster.
set -euo pipefail

# Same image as k8s/cnpg/cluster.yaml, pinned by digest: the tag is rebuilt
# and a newer build has a different pgvector version.
PG_IMAGE=ghcr.io/cloudnative-pg/postgresql:16.16-standard-trixie@sha256:56ff6dee0ae923d9b796fe645f7d39c46e109952dbecdf560db4d2a9c243e02a
FLYWAY_IMAGE=flyway/flyway:13.15.0
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
NEW=$(realpath "$1")
BASE=""
if [ -n "${2:-}" ] && [ -d "$2" ]; then BASE=$(realpath "$2"); fi
NET=mig-test
PG=mig-test-pg

cleanup() { docker rm -f "$PG" >/dev/null 2>&1 || true; docker network rm "$NET" >/dev/null 2>&1 || true; }
trap cleanup EXIT
cleanup

echo "== Check: no CREATE EXTENSION in the migrations (R1)"
if grep -rniE 'create[[:space:]]+extension' "$NEW"; then
  echo "Migrations must not create extensions, CNPG does that."
  exit 1
fi

echo "== Start PostgreSQL with the cluster image"
docker network create "$NET" >/dev/null
docker run -d --name "$PG" --network "$NET" --user 26 "$PG_IMAGE" bash -c '
  initdb -D /tmp/pg -U postgres -A trust >/dev/null &&
  echo "host all all all trust" >> /tmp/pg/pg_hba.conf &&
  exec postgres -D /tmp/pg -c listen_addresses="*"' >/dev/null
for _ in $(seq 1 30); do docker exec "$PG" pg_isready -q -U postgres && break; sleep 1; done

echo "== Set up like CNPG: app user without superuser, pgvector created by the superuser"
docker exec "$PG" psql -v ON_ERROR_STOP=1 -U postgres -qc "CREATE ROLE smart_user LOGIN" -c "CREATE DATABASE smart_db OWNER smart_user"
docker exec "$PG" psql -v ON_ERROR_STOP=1 -U postgres -d smart_db -tAc "CREATE EXTENSION vector" \
  -c "SELECT 'pgvector ' || extversion FROM pg_extension WHERE extname = 'vector'"

flyway() {
  local dir=$1; shift
  docker run --rm --network "$NET" -v "$dir":/flyway/sql:ro "$FLYWAY_IMAGE" \
    -url="jdbc:postgresql://$PG:5432/smart_db" -user=smart_user \
    -locations=filesystem:/flyway/sql "$@"
}

if [ -n "$BASE" ]; then
  echo "== Migrate the base branch, like the running database"
  flyway "$BASE" migrate
fi

echo "== Migrate this branch"
flyway "$NEW" migrate

echo "== Validate"
flyway "$NEW" validate

echo "== 06_tests.sql as smart_user"
if ! out=$(docker exec -i "$PG" psql -v ON_ERROR_STOP=1 -U smart_user -d smart_db -f - < "$ROOT/db/sem03/06_tests.sql" 2>&1); then
  echo "$out"
  exit 1
fi
echo "$out" | grep -E "PASSED|FAILED"
if echo "$out" | grep -q FAILED || ! echo "$out" | grep -q PASSED; then
  echo "Tests failed."
  exit 1
fi
echo "== All checks passed"
