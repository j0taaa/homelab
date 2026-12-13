#!/usr/bin/env bash
# Run from the homelab root after preparing the pinned image.
set -euo pipefail
umask 077
DEPLOY_ENV=${DEPLOY_ENV:-.env}
compose() { docker compose --env-file "$DEPLOY_ENV" -f duchinese-clone/compose.yml "$@"; }
sql() { compose exec -T duchinese-clone-db psql -Xq -v ON_ERROR_STOP=1 -U postgres -d hanzilane; }
password() { sed -n "s/^duchinese_clone__$1=//p" "$DEPLOY_ENV"; }

app_password=$(password db_password)
admin_password=$(password db_admin_password)
[[ "$app_password" =~ ^[[:xdigit:]]{64}$ && "$admin_password" =~ ^[[:xdigit:]]{64}$ && "$admin_password" != "$app_password" ]] ||
  { echo 'Expected distinct 32-byte hex credentials for HanziLane.' >&2; exit 1; }

image=$(compose config --images | grep '^hanzilane:')
expected=$(docker image inspect --format '{{.Id}}' "$image")
old=$(docker inspect --format '{{.Image}}' duchinese-clone 2>/dev/null || true)
if [[ -n "$old" && "$old" != "$expected" ]]; then
  docker image tag "$old" hanzilane:previous
fi

compose up -d --wait --wait-timeout 120 --pull never duchinese-clone-db
mkdir -p /srv/backups
backup="/srv/backups/hanzilane-$(date -u +%Y%m%d-%H%M%S)-pre-release.dump"
compose exec -T duchinese-clone-db pg_dump -U postgres -Fc hanzilane > "$backup.tmp"
compose exec -T duchinese-clone-db pg_restore --list < "$backup.tmp" >/dev/null
mv "$backup.tmp" "$backup"

migration_password=$(openssl rand -hex 32)
# Pass secrets over stdin. Restrict this temporary login even on a migration error.
trap 'echo "ALTER ROLE hanzi_migrate NOLOGIN PASSWORD NULL;" | sql' EXIT
{
  printf '\\set migration_password %s\n' "$migration_password"
  cat duchinese-clone/roles.sql
} | sql
export DATABASE_URL="postgresql://hanzi_migrate:${migration_password}@duchinese-clone-db:5432/hanzilane?schema=public"
time compose run --rm --no-deps -T -e DATABASE_URL duchinese-clone \
  sh -ec './node_modules/.bin/prisma migrate deploy && node --import tsx prisma/seed.ts'
unset DATABASE_URL
# Keep the current app password usable until migration and seeding succeed.
sql <<SQL
BEGIN;
ALTER ROLE hanzi_app LOGIN PASSWORD '$app_password';
ALTER ROLE hanzi_migrate NOLOGIN PASSWORD NULL;
SELECT format('GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.%I TO hanzi_app', tablename)
  FROM pg_tables WHERE schemaname = 'public' AND tablename <> '_prisma_migrations'
    AND tableowner = 'hanzi_migrate' \gexec
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO hanzi_app;
COMMIT;
SQL
trap - EXIT

# Remove the old Watchtower only after the replacement image and schema are ready.
if ! compose up -d --wait --wait-timeout 180 --remove-orphans --pull never ||
   [[ "$(docker inspect --format '{{.Image}}' duchinese-clone)" != "$expected" ]]; then
  echo 'Readiness or image verification failed.' >&2
  if [[ -n "$old" ]]; then
    docker image tag "$old" hanzilane:rollback
    printf 'services:\n  duchinese-clone:\n    image: hanzilane:rollback\n' |
      docker compose --env-file "$DEPLOY_ENV" -f duchinese-clone/compose.yml -f - up -d --no-deps --wait --wait-timeout 180 --pull never duchinese-clone
  fi
  exit 1
fi
# Existing volumes ignore POSTGRES_PASSWORD during startup. Rotate after switching
# away from the legacy client so the old application survives a failed migration.
printf "ALTER ROLE postgres PASSWORD '%s';\n" "$admin_password" | sql
echo "Verified $image. Backup saved to $backup"
