# THEYE Access Portal (`portal.theye.7void.uk`)

The cloud control centre for THEYE products — both a **website people sign in
to** and the **API the products' control apps read**. A buyer creates an account
here with the license key issued with their purchase; those same credentials
then work in the control app.

> This is THEYE's own portal. It is **not** `access.7void.uk` — that host
> serves the car sales system's control API. The four POS control apps default
> to `https://portal.theye.7void.uk`.

## Stack

Next.js 15 (App Router) · React 19 · TypeScript · `@neondatabase/serverless`.
Same conventions as `store_website/`.

## Tenancy — one Neon project, one database per client

```
Neon project
├── theye_control                 companies, accounts, license_keys, portal_audit
├── client_<company>              that company's synced till data (built by the till)
├── client_<other_company>        …
└── neondb                        Neon's default; holds nothing, used to run CREATE DATABASE
```

Every database is reached with the same host, so a connection string is the base
`DATABASE_URL` with its database name swapped (`lib/db.ts`). This keeps the whole
platform inside one free Neon project while still giving each client a genuinely
separate database — not a shared `company_id` column that one bad `WHERE` clause
could leak across.

### Isolation is enforced by Postgres, not by application code

Each client gets its **own Postgres login** (`client_<company>_app`), and the
connection string handed out on the dashboard uses that role — never the project
owner credential, which can open every database in the project.

This matters more than it looks: Postgres grants `CONNECT` on a new database to
`PUBLIC` by default, so creating a role is not enough on its own. Provisioning
therefore also runs

```sql
REVOKE CONNECT ON DATABASE <db> FROM PUBLIC;
GRANT  CONNECT ON DATABASE <db> TO   <db>_app;
```

`theye_control` and `neondb` are locked the same way, so no client role can open
them. Verified: company A's credential is refused on company B's database and on
`theye_control`, over both the pooled and the direct Neon endpoint.

> Note: `REVOKE` propagates to the **direct** endpoint immediately but the
> **pooled** endpoint (`-pooler`) caches authentication, so a revocation can take
> a few minutes to be enforced there. Cross-database grants are unaffected — only
> re-opening an already-permitted database is cached.

## Auth

| Holder | Credential | Carries |
|---|---|---|
| Control app | `Authorization: Bearer <token>` from `/api/control/login` | 12 h |
| Browser | `theye_session` cookie, HttpOnly + SameSite=Lax | 7 days |

Both are HMAC-SHA256 over a base64url payload (`lib/auth.ts`) — no session store
and no JWT dependency. The payload carries `db`, the company's own database, so
every `/api/control/*` read is pinned to the tenant that signed in and can never
be redirected by the caller.

Passwords are hashed with Node's built-in **scrypt** (`scrypt$N$salt$hash`).
The products' local SQLite deliberately keeps `password_plain` so a manager can
read staff credentials back on the counter PC — an internet-facing login must
never do that, which is why portal accounts are separate from the till's `staff`
table.

## Endpoints

### People

| Path | Purpose |
|---|---|
| `/` | landing; redirects to `/dashboard` when signed in |
| `/login` | sign in with username-or-e-mail |
| `/signup` | license-key–gated account creation |
| `/dashboard` | live overview + the connection string for the till |

### Control apps

| Method | Path | Returns |
|---|---|---|
| POST | `/api/control/login` | `{ token, companyName, product }` — manager only |
| GET | `/api/control/summary` | live Home overview |
| GET | `/api/control/books` | P&L, VAT owed, debtors, cash, trial balance |
| GET | `/api/control/sales` · `inventory` · `loans` · `expenses` · `shifts` · `audit` | recent rows |

`/books` is computed live from the double-entry journal (`accounts` /
`journal_lines`) the till posts, so it matches the counter exactly.

### Auth & admin

| Method | Path | Notes |
|---|---|---|
| POST | `/api/auth/signup` · `login` · `logout` | sets/clears the session cookie |
| GET | `/api/auth/me` | current session |
| POST | `/api/admin/migrate` | create/refresh `theye_control`; idempotent |
| POST/GET | `/api/admin/keys` | issue and list license keys |

Admin routes are gated by `ADMIN_SECRET` (`Authorization: Bearer` or
`X-Admin-Secret`), compared in constant time.

## Environment

| Var | Required | Purpose |
|---|---|---|
| `DATABASE_URL` | yes | Neon project owner connection string |
| `PORTAL_SECRET` | yes | HMAC secret signing tokens and cookies |
| `ADMIN_SECRET` | yes | gates `/api/admin/*` |
| `CONTROL_DATABASE_URL` | no | move the control plane to its own project |

In production the portal **refuses to sign tokens** if `PORTAL_SECRET` is unset,
rather than falling back to a guessable development secret.

## Operating it

```bash
# 1. create / refresh the control plane
curl -X POST https://portal.theye.7void.uk/api/admin/migrate \
  -H "Authorization: Bearer $ADMIN_SECRET"

# 2. issue a license key when a client buys a product
curl -X POST https://portal.theye.7void.uk/api/admin/keys \
  -H "Authorization: Bearer $ADMIN_SECRET" -H 'Content-Type: application/json' \
  -d '{"product":"agri_pos","issuedTo":"Kampala Agri Ltd","count":1}'
# -> { "keys": ["THEYE-XXXXX-XXXXX-XXXXX"] }
```

The buyer then signs up with that key, which provisions their database and
scoped role in one step. Valid `product` values are in `PRODUCTS`
(`lib/accounts.ts`): `agri_pos`, `pharma_pos`, `supermarket_pos`,
`produce_system`, `car_sales`.

## Local run

```bash
npm install
vercel env pull .env.local     # or set DATABASE_URL / PORTAL_SECRET / ADMIN_SECRET
npm run dev
```

## Who owns the client table schema

**The till, not the portal.** `pharma_pos/lib/services/cloud_sync.dart` derives
its cloud tables from the product's local SQLite with
`CREATE TABLE IF NOT EXISTS`, adds a `branch` column and keys every table on
`(branch, <pk>)` so several tills can share one company database. It excludes
`staff` on purpose — password hashes never leave the premises.

So provisioning creates an **empty** database plus a scoped role holding
`USAGE, CREATE` on `public`, and the first sync builds everything. Pre-creating
those tables here would win the `IF NOT EXISTS` race and leave the sync
inserting into a table with no `branch` column.

Consequence: a company that has never synced has **no tables at all**. Reads
treat a missing relation (SQLSTATE `42P01`) as "no data yet" — `/api/control/*`
record lists return `[]` and the overview returns zeros, so the control centre
shows a clean empty state instead of an error.

## How a till reaches this

It does **not** open Postgres. It binds once and pushes over HTTPS:

```
POST /api/sync/bind-machine   manager credentials + machineId -> token
POST /api/sync/tables         the shapes it intends to push
POST /api/sync/rows           one batch, one table
GET  /api/sync/commands       anything the owner wants done to it
POST /api/sync/commands       what it has actually carried out
```

This replaced a design where every till held the company's Postgres connection
string — in plain text, in `pos_profile.json`, beside the SMTP password, on a
machine sitting on a shop counter. That credential could read and drop the whole
database, and there was no way to revoke one till without changing it for all of
them.

A token is scoped to one machine, recorded in `machines`, and revocable. Which
database it writes to comes from its own claims and never from the request, so
the same rule now covers reads and writes: **the caller never names the database**.

`lib/mirror.ts` is where every decision that can be got wrong is made — the
conflict target, the DDL, the batch size, whether a table may be stored at all.
It is a port of the sync's own `cloud_mirror.dart` and carries its 30 cases,
each one a failure the first design had and could not see.

### Credentials are refused twice

The till will not send `produce_system.accounts` — a staff table with
`password_plain` under a name that belongs on any sane allowlist — and the
portal will not store it. Both checks exist because either alone is one mistaken
build away from being the only one.

## Sync coverage across the products

All twelve business products push through the shared `CloudSync` in
`shared/theye_pos`. `movie_box` has no cloud replica by design.

### Still holding a database credential

Out of scope for the sync rewrite, recorded so it is not mistaken for finished:

| Where | What |
|---|---|
| `car_sales_system/desktop_app` | `services/postgres_service.dart`, reached by three WhatsApp relay services |
| `car_sales_system/mobile_app` | `services/supabase_service.dart`, same subsystem |
| `pharma_pos/control_app` | opens Neon from the phone through `neon_api.dart` |

The first two are a WhatsApp relay that predates the sync and is independent of
it. The third is the last reader that has not moved onto `/api/control/*`, and
it is the only one with branch-aware reads and a `books()` — so moving it means
carrying those across, not dropping them.
