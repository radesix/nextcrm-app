#!/usr/bin/env bash
#
# Tests the migration that locks Supabase's Data API roles out of the public schema.
#
# CI's databases have no "anon" / "authenticated" roles, so there the migration does
# nothing and `prisma migrate deploy` proves nothing about it. This recreates a Supabase
# project's default grants, runs the real migration file, and checks that existing and
# later tables are closed. Everything happens in one transaction that is rolled back.
#
# Usage: DATABASE_URL=postgresql://... bash scripts/test-data-api-grants.sh
# Use a local or CI Postgres, connected as a role that may create roles.

set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/assert-local-db.sh

psql "$DATABASE_URL" --no-psqlrc --quiet -v ON_ERROR_STOP=1 <<'SQL'
BEGIN;

DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN', r);
    END IF;
  END LOOP;
END
$$;

-- What a Supabase project does by default.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO anon, authenticated, service_role;
CREATE TABLE public.data_api_probe_before (id serial PRIMARY KEY);

DO $$
BEGIN
  IF NOT has_table_privilege('anon', 'public.data_api_probe_before', 'SELECT') THEN
    RAISE EXCEPTION 'setup is wrong: anon should be able to read before the migration';
  END IF;
END
$$;

\i prisma/migrations/20270101120000_revoke_data_api_grants/migration.sql

CREATE TABLE public.data_api_probe_after (id serial PRIMARY KEY);

DO $$
DECLARE open_objects text;
BEGIN
  SELECT string_agg(r || ' on ' || c.relname, ', ') INTO open_objects
  FROM pg_class c, unnest(ARRAY['anon', 'authenticated']) AS r
  WHERE c.relnamespace = 'public'::regnamespace
    AND CASE c.relkind
      WHEN 'S' THEN has_sequence_privilege(r, c.oid, 'USAGE, SELECT, UPDATE')
      WHEN 'r' THEN has_table_privilege(r, c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')
      ELSE false
    END;
  IF open_objects IS NOT NULL THEN
    RAISE EXCEPTION 'Data API roles still have access: %', open_objects;
  END IF;

  IF NOT has_table_privilege('service_role', 'public.data_api_probe_after', 'SELECT') THEN
    RAISE EXCEPTION 'service_role lost its grants; the migration should leave it alone';
  END IF;
END
$$;

ROLLBACK;
SQL

echo "Data API grants: PASS (existing and later tables are closed to anon/authenticated)"
