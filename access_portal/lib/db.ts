import { neon, type NeonQueryFunction } from "@neondatabase/serverless";

// Re-exported so the many existing `from "@/lib/db"` importers are untouched.
export { slugify } from "./slug.ts";

import { isSealed, open } from "./secrets.ts";
import { slugify } from "./slug.ts";

export type Sql = NeonQueryFunction<false, false>;

/**
 * THEYE runs **one Neon project** holding:
 *
 *   theye_control        the control plane — companies, accounts, license_keys
 *   <company.db_name>    one database per client company, holding the tables
 *                        that company's till syncs up (staff, products, sales,
 *                        loans, expenses, shifts, audit_log, and the ledger)
 *
 * Every database is reached with the same role and host, so a connection string
 * is just the base `DATABASE_URL` with its database name swapped. That keeps
 * the whole platform inside a single free Neon project while still giving each
 * client a genuinely separate database, rather than a shared `company_id`
 * column that one bad WHERE clause could leak across.
 */

/** Database names we generate and accept. Anything else is rejected. */
const DB_NAME = /^[a-z][a-z0-9_]{2,62}$/;

export const CONTROL_DB = "theye_control";

export class DbConfigError extends Error {}

/** Guard every identifier that reaches a connection string or DDL. */
export function assertDbName(dbName: string): void {
  if (!DB_NAME.test(dbName)) {
    throw new DbConfigError(`unsafe database name: ${JSON.stringify(dbName)}`);
  }
}

/**
 * Rewrite the database name in a Postgres URL, leaving credentials, host and
 * query parameters (Neon needs `sslmode`/`channel_binding`) untouched.
 */
export function withDatabase(url: string, dbName: string): string {
  assertDbName(dbName);
  const u = new URL(url);
  u.pathname = `/${dbName}`;
  return u.toString();
}

/**
 * The names a Postgres connection string arrives under, in order of preference.
 *
 * `DATABASE_URL` is what this portal has always read and what the Neon–Vercel
 * integration sets. The `POSTGRES_*` pair is the older Vercel Postgres naming,
 * which the same integration also sets and which its quickstart panel is the
 * one that actually shows you — so a perfectly correct install can leave
 * somebody staring at "DATABASE_URL is not configured" with a working database
 * attached. Reading either costs one line and removes that whole class of
 * afternoon.
 *
 * Pooled before unpooled: every query here is a short statement over the HTTP
 * driver, which is what the pooled endpoint is for. `ensureDatabase` is the one
 * exception — `CREATE DATABASE` — and Neon runs it on either.
 */
const URL_VARS = [
  "DATABASE_URL",
  "POSTGRES_URL",
  "DATABASE_URL_UNPOOLED",
  "POSTGRES_URL_NON_POOLING",
] as const;

function baseUrl(): string {
  for (const name of URL_VARS) {
    const url = process.env[name];
    if (url && url.trim()) return url.trim();
  }
  throw new DbConfigError(
    `No database connection string is configured for this portal. ` +
      `Set one of: ${URL_VARS.join(", ")}.`,
  );
}


/**
 * Turn a company name into a stable database name — `Kampala Agri Ltd` becomes
 * `client_kampala_agri_ltd`. Prefixed so client databases are never confused
 * with `theye_control`, `neondb` or `postgres`.
 */
export function dbNameFor(companyName: string, suffix = ""): string {
  const slug = slugify(companyName).replace(/-/g, "_").slice(0, 40);
  const name = `client_${slug || "company"}${suffix ? `_${suffix}` : ""}`;
  assertDbName(name);
  return name;
}

/** The control plane: accounts, companies and license keys. */
export function controlDb(): Sql {
  // An explicit CONTROL_DATABASE_URL wins so the control plane can be moved to
  // its own Neon project later without touching any calling code.
  const url = process.env.CONTROL_DATABASE_URL;
  return neon(url || withDatabase(baseUrl(), CONTROL_DB));
}

/**
 * One client company's own database, by name, inside the shared project.
 *
 * The older shape, kept because every company created before per-company Neon
 * lives this way and must keep working. New ones go through [companyDbFor].
 */
export function companyDb(dbName: string): Sql {
  return neon(withDatabase(baseUrl(), dbName));
}

/**
 * One client company's own database, whichever shape it is in.
 *
 * A company that has its own Neon project carries a sealed connection string;
 * one from before that has only a name inside the shared project. Asking by
 * company id rather than by database name is what lets this tell them apart —
 * the name alone cannot say which project it is in.
 *
 * The lookup is one query against the control database per request. That is
 * the cost of per-company isolation, and it is the right cost: the alternative
 * is putting a live credential in the bearer token every till holds.
 */
export async function companyDbFor(companyId: number): Promise<Sql> {
  const rows = (await controlDb()`
    SELECT db_name, database_url_sealed
    FROM companies WHERE id = ${companyId} LIMIT 1
  `) as { db_name: string; database_url_sealed: string | null }[];

  const row = rows[0];
  if (!row) {
    throw new DbConfigError(`No company with id ${companyId}`);
  }
  if (isSealed(row.database_url_sealed)) {
    return neon(open(row.database_url_sealed!));
  }
  // The shared project. assertDbName still applies: the name reaches SQL as
  // an identifier and has never been safe to trust unchecked.
  return companyDb(row.db_name);
}

/**
 * Connection to the Neon project's default database. `CREATE DATABASE` cannot
 * run from inside the database being created, so provisioning goes through
 * whatever database `DATABASE_URL` points at.
 */
export function adminDb(): Sql {
  return neon(baseUrl());
}

/**
 * The database `DATABASE_URL` points at (Neon's default `neondb`). It holds no
 * client data — provisioning just needs somewhere to run `CREATE DATABASE` from
 * — but PUBLIC gets CONNECT on it by default, so it is locked down too.
 */
export function defaultDbName(): string {
  const name = new URL(baseUrl()).pathname.replace(/^\//, "");
  assertDbName(name);
  return name;
}

/** The Postgres login name that owns a client's data. */
export function roleNameFor(dbName: string): string {
  assertDbName(dbName);
  const name = `${dbName}_app`.slice(0, 62);
  assertDbName(name);
  return name;
}

/**
 * The connection string a client's till syncs to, built from that company's
 * **own** scoped role — never the project owner credential, which can reach
 * every database in the project. Shown on the dashboard so the setup wizard's
 * cloud mode can be filled in without the developer mailing credentials around.
 */
export function companyConnectionString(
  dbName: string,
  role: string,
  password: string,
): string {
  const u = new URL(withDatabase(baseUrl(), dbName));
  u.username = encodeURIComponent(role);
  u.password = encodeURIComponent(password);
  return u.toString();
}
