# Supabase on Vercel (connections, pooling, serverless)

> **Read before** setting `DATABASE_URL`, tuning a connection pool, or debugging a
> "Failed query" / `ENETUNREACH` / `EMAXCONNSESSION` incident. This is about the
> *connection shape* between Vercel's serverless runtime (and CI) and hosted
> Supabase Postgres — load-bearing and easy to get wrong. In this fork Supabase is
> the **database host only** (Prisma + `@prisma/adapter-pg` own the connection; no
> `supabase-js`, no Supabase Auth), so §1–4 are about the Postgres connection string
> Prisma reads from `DATABASE_URL`. §5 covers database grants: read it before adding a
> `GRANT`, function or view in a migration. Pairs with
> `docs/guides/process/CI_AND_ENVIRONMENT_DESIGN.md` §9.

---

## 1. Always connect through the IPv4 shared pooler — never the direct host

`db.<ref>.supabase.co` (the direct/dedicated host) is **IPv6-only**; IPv4 there is a
paid add-on. **Vercel builds + runtime and GitHub runners are IPv4-only.** So every
server-side connection must go through the **shared pooler**:

```
postgresql://postgres.<ref>:<pw>@aws-<n>-<region>.pooler.supabase.com:5432/postgres
```

- **Tell for the wrong (direct) string:** host `db.<ref>.supabase.co` + a plain
  `postgres` username (the pooler user is `postgres.<ref>`).
- **The failure is loud and misleading.** When Supabase drops the direct IPv4
  A-record, *every* Vercel build fails at once at prerender with
  `ENETUNREACH <ipv6-addr>` — so a docs-only commit that happened to trigger the
  build looks like the cause. It isn't; the connection string is.
- The **shared** pooler serves both modes and is IPv4 — you do **not** need the $4/mo
  dedicated-IPv4 add-on to build/run on Vercel.

## 2. Session pooler (5432) vs transaction pooler (6543)

The same shared pooler host offers two ports:

| Port | Mode | Use for |
|---|---|---|
| **5432** | Session | `prisma migrate deploy`, DDL, prepared statements, long-lived sessions, the CI build |
| **6543** | Transaction | Serverless app runtime at scale — multiplexes aggressively |

Getting this wrong fails migrations in confusing ways (transaction mode breaks
prepared statements/DDL, and Prisma's migration engine relies on both). Rule of
thumb: **`prisma migrate deploy` and the CI build → 5432; serverless request
handlers at launch → 6543.** The migration workflows
(`migrate-qa.yml` / `migrate-production.yml`) always target the session pooler.

## 3. Serverless pool exhaustion — cap `DB_POOL_MAX`, and mind geography

Each Vercel function **instance** opens its own `pg` pool (the one Prisma's
`@prisma/adapter-pg` wraps). Against a session-mode
pooler, a cold-start fan-out or a prerender pass can exhaust the small server-side
`pool_size` **with zero real users** (`EMAXCONNSESSION`), cascading into "Failed
query" across every route at one instant.

- **Cap `DB_POOL_MAX` on every env scope** (DEV, QA, PRODUCTION) — a prod-only fix
  leaves QA exposed. The kit ships `DB_POOL_MAX=3`. **Never `1`** — a 1-connection
  pool deadlocks concurrent-query prerenders (pages issue multiple queries per
  render). Note the per-instance cap alone can't save you: enough concurrent warm
  instances (instances × `DB_POOL_MAX`) still overrun a 15-connection session pool.
- **For launch traffic, move request handlers to the transaction pooler (6543)** —
  it multiplexes, so N warm instances stop each holding a dedicated session. In
  this fork the runtime reads **`RUNTIME_DATABASE_URL`** (the `:6543` string) via
  `lib/db/runtime-database-url.ts`; `DATABASE_URL` stays on the **session** pooler
  (`:5432`) because `prisma migrate deploy` (run in the Vercel build) needs it, and
  the runtime falls back to it when `RUNTIME_DATABASE_URL` is blank. **Roll out per
  scope, QA/Preview first, then Production** — a missing/blank value is a safe no-op
  (runtime keeps using `DATABASE_URL`), so nothing can break a deploy.
  - The `:6543` string is the `:5432` one with the port changed — same host
    (`…pooler.supabase.com`), same `postgres.<ref>` user, same password/db.
  - Do **not** point `DATABASE_URL` itself at `:6543`: transaction mode breaks
    `prisma migrate deploy` (DDL/advisory locks). Only the runtime var moves.
- **Co-locate the DB region with the Vercel region.** Connection *mode* never fixes
  geography: one project saw avg query time drop **~900 ms → ~33 ms** purely from
  putting the DB in the same region as the compute. A cross-region hop dwarfs any
  pooling tweak.

## 4. Any long-lived `pg.Pool` MUST have a Pool-level `error` handler

Supabase's Supavisor pooler reaps idle server connections as routine housekeeping;
`pg` surfaces that as an `'error'` event **on the Pool object**. With no Pool-level
listener, Node escalates it to an **uncaught exception that kills the warm function
instance** (`57P01 terminating connection due to administrator command`).

This fork drives Prisma through the `pg` driver adapter, so the `pg.Pool` is
yours to construct — attach the handler to the same Pool you hand to the adapter:

```ts
import { Pool } from 'pg'
import { PrismaPg } from '@prisma/adapter-pg'
import { PrismaClient } from '@prisma/client'

const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  max: Number(process.env.DB_POOL_MAX ?? 3),
})
pool.on('error', (err) => {
  // Supavisor idle-reap etc. — log and swallow; the pool re-establishes on next use.
  console.error('[pg pool] idle client error (non-fatal):', err.message)
})
const prisma = new PrismaClient({ adapter: new PrismaPg(pool) })
```

**Don't assume Prisma or the adapter did this** — the driver adapter wraps the Pool
you pass but does not add a Pool-level `error` listener for you (and the default
Prisma engine, without a driver adapter, hides the Pool entirely). Verify the Pool
itself has one.

---

## 5. The Data API roles get no access to our tables

Every Supabase project runs a web API (the Data API, PostgREST) in front of the
database. Requests to it run as the `anon` or `authenticated` role. By default, a
project grants both roles **every** privilege on every table in `public`, including
tables created later. We have no RLS, so a request carrying the project's publishable key
would skip the application's checks completely. We never use that API.

The migration `20270101120000_revoke_data_api_grants` takes those grants back and
changes the default privileges, so tables and sequences that later migrations create
start closed too. Prisma connects as `postgres`, which owns the tables, so the app
and migrations are unaffected.

- **Don't grant to `anon` or `authenticated`** in a migration. `check-invariants.sh`
  fails on it. If a feature ever needs the Data API, enable RLS and add policies on
  that table first, then grant only what it needs and update the check.
  `scripts/test-data-api-grants.sh` tests the migration itself (Guardrails runs it).
- **Default privileges follow the creating role.** They cover objects created by
  `postgres` (migrations and the dashboard's SQL editor). Tables created by another
  role are not covered.
- **Functions are not covered.** Postgres lets every role run a new function in
  `public`. Don't add a `SECURITY DEFINER` function there without
  `REVOKE EXECUTE ... FROM PUBLIC, anon, authenticated` in the same migration.
- **`service_role` is untouched.** It needs the secret key, which the app doesn't have.
- **Check it:** both queries return 0 on a hosted project. The first covers existing
  tables, the second covers tables created later.

```sql
SELECT count(*) FROM pg_class c, unnest(ARRAY['anon', 'authenticated']) AS r
WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p', 'v', 'm')
  AND (has_table_privilege(r, c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')
    OR has_any_column_privilege(r, c.oid, 'SELECT, INSERT, UPDATE'));

SELECT count(*) FROM pg_default_acl d, aclexplode(d.defaclacl) a
WHERE d.defaclnamespace = 'public'::regnamespace
  AND d.defaclrole = 'postgres'::regrole AND d.defaclobjtype IN ('r', 'S')
  AND a.grantee::regrole::text IN ('anon', 'authenticated');
```

**Rollback:** ship a new migration with this body, and relax check 8 in
`check-invariants.sh`. It restores Supabase's defaults, which reopens every table.

```sql
DO $$
DECLARE
  api_role text;
BEGIN
  FOR api_role IN
    SELECT rolname FROM pg_roles WHERE rolname IN ('anon', 'authenticated')
  LOOP
    EXECUTE format('GRANT ALL ON ALL TABLES IN SCHEMA public TO %I', api_role);
    EXECUTE format('GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO %I', api_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO %I', api_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO %I', api_role);
  END LOOP;
END
$$;
```

---

## Quick reference

- `DATABASE_URL` → shared pooler host, `postgres.<ref>` user, port **5432** for
  `prisma migrate deploy`/build (and the runtime fallback).
- `RUNTIME_DATABASE_URL` → same host/user, port **6543** (transaction) for the
  serverless runtime pool; optional, falls back to `DATABASE_URL`; QA before Prod.
- `DB_POOL_MAX` → set on **all** scopes; never `1`.
- DB region == Vercel region.
- Every `pg.Pool` (including the one behind `@prisma/adapter-pg`) → a
  `pool.on('error', …)` handler.
- `anon` / `authenticated` (the Supabase Data API roles) → no grants on `public` (§5).
