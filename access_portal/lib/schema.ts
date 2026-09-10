import type { Sql } from "./db.ts";

/**
 * DDL for the two kinds of database in the THEYE Neon project.
 *
 * `CONTROL_DDL` builds the control plane (`theye_control`) — the accounts a
 * buyer creates at portal.theye.7void.uk, the company each account belongs to,
 * and the license keys that gate signup.
 *
 * There is deliberately no DDL for client databases here: each product's
 * `CloudSync` creates its own cloud tables from its local SQLite, keyed on
 * `(branch, <pk>)`. See [provisionCompanyDatabase].
 */

/**
 * The order book, kept separately so it can be applied on its own.
 *
 * Everything else here is created by `POST /api/admin/migrate`, which is
 * behind `ADMIN_SECRET` — fine for tables that exist before the first
 * customer does. These do not: a buyer arriving at a freshly deployed
 * portal must be able to complete a purchase without anybody having run
 * anything first, or the self-serve flow is self-serve right up until the
 * moment it needs us. `orders.ts` applies this list once per instance, and
 * every statement is `IF NOT EXISTS`, so doing so costs nothing after the
 * first time.
 */
export const ORDERS_DDL: string[] = [
  // A purchase, from the moment somebody asks for a system to the moment they
  // hold the key that unlocks it.
  //
  // This exists so that buying does not go through a person. Before it, every
  // sale meant 7VoidLabs running `POST /api/admin/keys` by hand and sending
  // the key on by e-mail or WhatsApp — which is fine for the first customer
  // and impossible for the hundredth, and which means nobody can buy at two in
  // the morning.
  //
  // The row is the audit trail of that automation: what was asked for, what
  // was charged, which provider took the money, what it called the
  // transaction, and which key was handed back. `reference` is the buyer's
  // side of it — the thing they quote when something goes wrong — and is
  // deliberately not the primary key, so the id stays private.
  //
  // `license_key` is set only at fulfilment. An order with a NULL key that is
  // marked paid is the shape of a failure worth alerting on: money taken,
  // nothing delivered.
  `CREATE TABLE IF NOT EXISTS orders (
     id           bigserial PRIMARY KEY,
     reference    text NOT NULL UNIQUE,
     product      text NOT NULL,
     company_name text NOT NULL,
     email        text NOT NULL,
     amount       bigint NOT NULL DEFAULT 0,
     currency     text NOT NULL DEFAULT 'UGX',
     provider     text NOT NULL DEFAULT 'none',
     provider_ref text NOT NULL DEFAULT '',
     status       text NOT NULL DEFAULT 'pending',
     license_key  text REFERENCES license_keys(key) ON DELETE SET NULL,
     created_at   timestamptz NOT NULL DEFAULT now(),
     paid_at      timestamptz,
     fulfilled_at timestamptz
   )`,
  // Both indexes serve the rate limiter, which counts recent orders per buyer
  // before it will start another. Without them that count is a sequential scan
  // on the one table every checkout touches.
  `CREATE INDEX IF NOT EXISTS orders_email_recent
     ON orders (lower(email), created_at DESC)`,
  `CREATE INDEX IF NOT EXISTS orders_status
     ON orders (status, created_at DESC)`,
];

export const CONTROL_DDL: string[] = [
  `CREATE TABLE IF NOT EXISTS companies (
     id          bigserial PRIMARY KEY,
     slug        text NOT NULL UNIQUE,
     name        text NOT NULL,
     product     text NOT NULL,
     db_name     text NOT NULL UNIQUE,
     status      text NOT NULL DEFAULT 'active',
     created_at  timestamptz NOT NULL DEFAULT now()
   )`,
  // The company's *own* Postgres login, scoped by GRANT CONNECT to just its
  // database. The till syncs with this, never with the project owner
  // credential — that one can reach every database in the project.
  // When the hybrid subscription runs out.
  //
  // The licence key's `expires_at` was checked once, at redemption, and never
  // again — so a company that stopped paying kept syncing forever. A key is
  // redeemed once; a subscription is a thing that lapses, and it belongs on
  // the company.
  //
  // NULL means it does not lapse. That is the offline product, and any company
  // 7VoidLabs decides to leave open.
  `ALTER TABLE companies ADD COLUMN IF NOT EXISTS subscription_until timestamptz`,
  // Which features this company's tills may use, as {feature: bool}.
  //
  // A column rather than a table because it is a small map read whole on every
  // sync and written whole by the control app -- a join would buy nothing. NULL
  // means no restrictions, which is what every existing company has and what a
  // new one gets: the till defaults everything on, so an absent map and an
  // empty map mean the same thing and neither can accidentally close a shop.
  `ALTER TABLE companies ADD COLUMN IF NOT EXISTS features jsonb`,
  // The company's own Neon project, sealed.
  //
  // Each hybrid customer gets their own Neon project rather than a database
  // inside a shared one, so this holds a whole connection string — a live
  // credential, not a name. Sealed with AES-256-GCM under a key derived from
  // PORTAL_SECRET, which lives in the environment and never here: a dump of
  // this table is then ciphertext rather than a list of working logins to
  // every client's books.
  //
  // NULL means the older shape — a database inside the shared project, reached
  // by composing DATABASE_URL with db_name. Both work, which is what makes
  // this a migration rather than a flag day.
  `ALTER TABLE companies ADD COLUMN IF NOT EXISTS database_url_sealed text`,
  `ALTER TABLE companies ADD COLUMN IF NOT EXISTS neon_project_id text`,
  `ALTER TABLE companies ADD COLUMN IF NOT EXISTS db_role text`,
  `ALTER TABLE companies ADD COLUMN IF NOT EXISTS db_password text`,
  // A data: URI, shown on the left of this company's own sign-in page —
  // set once by a manager in Settings, and by nobody before that (the
  // column is NULL, and the sign-in page falls back to a plain default).
  // Kept as text rather than a separate table or object storage: it is one
  // small image per company, read far more often than written, and this
  // way a company's whole record — including its face — is one row.
  `ALTER TABLE companies ADD COLUMN IF NOT EXISTS login_image text`,
  `CREATE TABLE IF NOT EXISTS accounts (
     id             bigserial PRIMARY KEY,
     company_id     bigint NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
     email          text NOT NULL,
     username       text NOT NULL,
     password_hash  text NOT NULL,
     role           text NOT NULL DEFAULT 'manager',
     status         text NOT NULL DEFAULT 'active',
     created_at     timestamptz NOT NULL DEFAULT now(),
     last_login_at  timestamptz
   )`,
  // An account belongs to a person, not to a machine.
  //
  // A pharmacy with three dispensers is three people, each of whom may sit at
  // their own counter, at a colleague's, or at a browser away from the shop.
  // These columns are what make that one account rather than three unrelated
  // local logins — modelled on nsb's `sales_users`, which has been carrying
  // exactly this shape in production.
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS assigned_machine_id text`,
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS machine_locked boolean
     NOT NULL DEFAULT false`,
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS lock_message text`,
  // Two presences, not one. The same person signed in at their till and in a
  // browser is one account seen twice, and an owner wants to see both.
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS desktop_last_seen_at
     timestamptz`,
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS web_last_seen_at timestamptz`,
  // Recovery when the username is forgotten along with the password, which is
  // the case that actually happens. The question is answered against the
  // account found by *email*, because an email is the one identifier nobody
  // forgets — and answering correctly returns the username as well as setting
  // a new password.
  //
  // The answer is hashed with the same salted scrypt as a password rather than
  // a bare digest: it is a secret of the same kind, and often a weaker one.
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS security_question text`,
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS security_answer_hash text`,
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS security_failed_attempts
     integer NOT NULL DEFAULT 0`,
  `ALTER TABLE accounts ADD COLUMN IF NOT EXISTS security_locked_until
     timestamptz`,
  // Case-insensitive and globally unique: the control apps send one identifier
  // field ("Manager username"), so it must resolve to exactly one account.
  `CREATE UNIQUE INDEX IF NOT EXISTS accounts_email_key
     ON accounts (lower(email))`,
  `CREATE UNIQUE INDEX IF NOT EXISTS accounts_username_key
     ON accounts (lower(username))`,
  `CREATE TABLE IF NOT EXISTS license_keys (
     key          text PRIMARY KEY,
     product      text NOT NULL,
     issued_to    text NOT NULL DEFAULT '',
     company_id   bigint REFERENCES companies(id) ON DELETE SET NULL,
     redeemed_by  bigint REFERENCES accounts(id) ON DELETE SET NULL,
     redeemed_at  timestamptz,
     expires_at   timestamptz,
     created_at   timestamptz NOT NULL DEFAULT now()
   )`,
  ...ORDERS_DDL,
  // Which machines are allowed to push, and which account each one syncs as.
  //
  // A till holds no database credential now — it binds once with the manager's
  // portal password and keeps a token. This table is what makes that token
  // revocable and what stops one compromised machine speaking for the whole
  // company: the binding is per machine, and a machine already bound to another
  // account is refused rather than silently re-pointed.
  `CREATE TABLE IF NOT EXISTS machines (
     id           bigserial PRIMARY KEY,
     company_id   bigint NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
     account_id   bigint NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
     machine_id   text NOT NULL,
     name         text NOT NULL DEFAULT '',
     site         text NOT NULL DEFAULT 'main',
     status       text NOT NULL DEFAULT 'active',
     bound_at     timestamptz NOT NULL DEFAULT now(),
     last_seen_at timestamptz
   )`,
  `CREATE UNIQUE INDEX IF NOT EXISTS machines_identity_key
     ON machines (company_id, machine_id)`,
  // The downlink THEYE has never had: the control app writes here and the till
  // picks its instructions up on the next push.
  `CREATE TABLE IF NOT EXISTS sync_commands (
     id           bigserial PRIMARY KEY,
     company_id   bigint NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
     machine_id   text,
     command      text NOT NULL,
     payload      jsonb NOT NULL DEFAULT '{}'::jsonb,
     created_at   timestamptz NOT NULL DEFAULT now(),
     delivered_at timestamptz
   )`,
  `CREATE INDEX IF NOT EXISTS sync_commands_pending
     ON sync_commands (company_id, delivered_at)`,
  // Portal-level audit: signups, sign-ins, provisioning. Separate from each
  // company's own audit_log, which records till activity.
  `CREATE TABLE IF NOT EXISTS portal_audit (
     id      bigserial PRIMARY KEY,
     at      timestamptz NOT NULL DEFAULT now(),
     actor   text NOT NULL DEFAULT '',
     action  text NOT NULL,
     detail  text NOT NULL DEFAULT ''
   )`,
];

/** Apply a list of DDL statements in order. Neon HTTP runs one per request. */
export async function applyDdl(sql: Sql, statements: string[]): Promise<void> {
  for (const statement of statements) {
    await sql(statement);
  }
}
