-- Supabase's Data API signs requests in as the "anon" and "authenticated" roles,
-- and a Supabase project grants both roles every privilege on each table in "public".
-- This app never uses the Data API (Prisma connects as the table owner), and the
-- tables have no RLS, so those grants only bypass the application's own checks.
--
-- Takes the grants back on existing tables, and stops tables created later by the
-- role that runs migrations from getting them. Does nothing on a database without
-- these roles (CI, the Docker dev database, self-hosted Postgres).
-- "service_role" keeps its grants: it needs the project's secret key.
-- Rollback: docs/guides/platform/SUPABASE_ON_VERCEL.md, section 5.
DO $$
DECLARE
  api_role text;
BEGIN
  FOR api_role IN
    SELECT rolname FROM pg_roles WHERE rolname IN ('anon', 'authenticated')
  LOOP
    EXECUTE format('REVOKE ALL ON ALL TABLES IN SCHEMA public FROM %I', api_role);
    EXECUTE format('REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM %I', api_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON TABLES FROM %I', api_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE ALL ON SEQUENCES FROM %I', api_role);
  END LOOP;
END
$$;
