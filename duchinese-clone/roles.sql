-- Run over the container-local socket as the bootstrap role, on the app database only.
\set ON_ERROR_STOP on
BEGIN;
SELECT 'CREATE ROLE hanzi_app' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'hanzi_app') \gexec
SELECT 'CREATE ROLE hanzi_migrate' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'hanzi_migrate') \gexec
ALTER ROLE hanzi_app NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
ALTER ROLE hanzi_migrate LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT PASSWORD :'migration_password';
GRANT USAGE, CREATE ON SCHEMA public TO hanzi_migrate;
GRANT USAGE ON SCHEMA public TO hanzi_app;
-- Transfer only the application schema on installations created with the old owner.
SELECT format('ALTER TYPE public.%I OWNER TO hanzi_migrate', typname)
  FROM pg_type WHERE typnamespace = 'public'::regnamespace AND typtype = 'e' AND typowner = 'postgres'::regrole \gexec
SELECT format('ALTER TABLE public.%I OWNER TO hanzi_migrate', tablename)
  FROM pg_tables WHERE schemaname = 'public' AND tableowner = 'postgres' \gexec
-- Only grant runtime access after a successful migration. Never grant access
-- to Prisma's migration history, including while a migration is running.
SELECT 'REVOKE ALL ON TABLE public._prisma_migrations FROM hanzi_app'
  WHERE to_regclass('public._prisma_migrations') IS NOT NULL \gexec
COMMIT;
