# HanziLane deployment

The [application repository](https://github.com/j0taaa/duchinese-clone) contains the Next.js server, Expo client, database schema and tests. The image in [compose.yml](compose.yml) pins the full application commit. Change that SHA to release a tested revision. Verify the source and its CI results before merging the homelab change to `main`.

## Configuration

Keep the server `.env` and database dumps owner-readable only. Generate separate values with `openssl rand -hex 32` for `duchinese_clone__db_password` and `duchinese_clone__db_admin_password`. Store them as `DUCHINESE_CLONE__DB_PASSWORD` and `DUCHINESE_CLONE__DB_ADMIN_PASSWORD` in GitHub Actions secrets. Preserve the auth secret across releases. The app uses `hanzi_app` for normal queries. Only the deployment job enables the temporary schema owner `hanzi_migrate`.

The remaining variables appear in [the environment template](../.env.example). Leave AI and Pix keys empty for a reader-only installation. Before enabling checkout, verify the AI provider and configure signed JayMoney callbacks at `https://chinese.<base-domain>/api/billing/jaymoney/webhook`. The server retries stalled payment and refund reconciliation every minute.

## Release and recovery

[Actions](../.github/workflows/deploy.yml) serializes releases on the server. [The deployment script](../.github/deploy.sh) compares stack files and rendered configuration, prepares the selected images before updating services and records the last successful commit. Manual dispatch on `main` reconciles every configured stack. The server builds the pinned public source directly. No registry tag or Watchtower timer triggers production updates.

[The rollout](rollout.sh) takes a timestamped custom-format dump under `/srv/backups`, checks the archive listing, applies migrations and changed seeds, then waits for readiness and verifies the running image ID. A failed application health check restores the previously running image when available. The local tag `hanzilane:previous` retains the last different image. Keep schema changes backward-compatible because image rollback leaves the migrated database in place. A database container replacement can still temporarily interrupt requests.

- For a failed pull or build, correct the source or connectivity and rerun the workflow.
- For a failed migration, keep the old service available. Inspect Prisma migration status and the database before resolving the migration. A partial migration can require manual repair. Avoid blindly rerunning SQL or marking a migration complete.
- To roll back a release permanently, pin the last working application SHA and deploy again. Check `/api/health` and a public lesson after recovery.
- For a restore drill, create an isolated PostgreSQL 16 instance with an empty `hanzilane` database. Use `pg_restore --exit-on-error --no-owner --no-privileges` against that instance, apply the role setup and run migrations, seeding and readiness checks there. Use disposable credentials, disable external providers and keep the instance off the proxy network. Rehearse recovery before any production cutover. Preserve a fresh copy of current data before switching databases.

Dumps contain private user data. Copy verified backups to encrypted storage outside the host and review retention and disk usage regularly. The rollout leaves dumps in place for operator-managed retention.
