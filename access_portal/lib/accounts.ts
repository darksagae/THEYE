import crypto from "crypto";

import {
  CONTROL_DB,
  adminDb,
  assertDbName,
  companyDb,
  controlDb,
  dbNameFor,
  defaultDbName,
  roleNameFor,
  slugify,
} from "./db.ts";
import { CONTROL_DDL, applyDdl } from "./schema.ts";
import { createCompanyProject, neonConfigured } from "./neon.ts";
import { seal } from "./secrets.ts";

// The catalogue lives in `products.ts` — see the note there for why. Re-exported
// so the routes and pages that have always imported it from here still can.
export { PRODUCTS, PRODUCT_LABELS } from "./products.ts";
export type { Product } from "./products.ts";

export interface Company {
  id: number;
  slug: string;
  name: string;
  product: string;
  db_name: string;
  status: string;
  /** When the hybrid subscription lapses. Null means it does not. */
  subscription_until?: string | null;
  created_at: string;
  /** A data: URI shown on this company's sign-in page, or null for none set. */
  login_image?: string | null;
}

/**
 * Why this company may not be served, or null if it may.
 *
 * One function because there are three doors — the browser, the control apps
 * and the tills — and a company that is refused at one and served at another
 * is worse than one refused everywhere: the owner sees the till still working
 * and concludes the web is broken.
 *
 * The message is written to be read by whoever is standing in front of the
 * screen, not by us. "Renew to carry on" is something a shopkeeper can act on;
 * "403" is not.
 */
export function companyRefusal(company: Company): string | null {
  if (company.status !== "active") {
    return "This company's portal is suspended. Contact 7VoidLabs.";
  }
  const until = company.subscription_until;
  if (until && new Date(String(until)) < new Date()) {
    return (
      "This company's subscription has ended. The records on the counter " +
      "machine are untouched and still work offline — renew to carry on " +
      "syncing, or write to support@7void.uk."
    );
  }
  return null;
}

export interface Account {
  id: number;
  company_id: number;
  email: string;
  username: string;
  password_hash: string;
  role: string;
  status: string;
}

/** Raised for conditions the sign-up form should show back to the user. */
export class SignupError extends Error {
  // Assigned in the body rather than declared as a constructor parameter
  // property: `node --test --experimental-strip-types` runs this package's
  // tests, and strip-only mode cannot erase a parameter property. Same public
  // shape, and it keeps every module in lib/ importable from a test.
  readonly status: number;

  constructor(message: string, status = 400) {
    super(message);
    this.status = status;
  }
}

// ---------------------------------------------------------------------------
// Migrations & provisioning
// ---------------------------------------------------------------------------

/** Create `theye_control` (idempotent) and bring its tables up to date. */
export async function migrateControlPlane(): Promise<void> {
  await ensureDatabase(CONTROL_DB);
  await applyDdl(controlDb(), CONTROL_DDL);
  // No client role may ever open the control plane, and PUBLIC gets CONNECT on
  // a new database by default — so close it explicitly. Same for the project's
  // default database, which every client role could otherwise open.
  await lockDownDatabase(CONTROL_DB);
  try {
    await lockDownDatabase(defaultDbName());
  } catch (e) {
    // Not fatal: the default database holds no client data, and on some Neon
    // projects it is not owned by the role the portal connects as.
    console.warn("could not revoke PUBLIC connect on the default database", e);
  }
}

/**
 * `CREATE DATABASE` is not transactional and has no `IF NOT EXISTS`, so check
 * the catalogue first. Runs against the project's default database because a
 * database cannot be created from inside itself.
 */
export async function ensureDatabase(dbName: string): Promise<boolean> {
  assertDbName(dbName);
  const admin = adminDb();
  const existing = (await admin`
    SELECT 1 FROM pg_database WHERE datname = ${dbName} LIMIT 1
  `) as unknown[];
  if (existing.length > 0) return false;
  // Safe to interpolate: assertDbName has restricted this to [a-z0-9_].
  await admin(`CREATE DATABASE "${dbName}"`);
  return true;
}

/**
 * Create a client company's own database and a Postgres login scoped to it.
 *
 * The **till owns the table schema, not the portal**. Each product's
 * `CloudSync` (`lib/services/cloud_sync.dart`) derives its cloud tables from
 * that product's local SQLite with `CREATE TABLE IF NOT EXISTS`, adds a
 * `branch` column and keys every table on `(branch, <pk>)` so several tills can
 * share one company database. Pre-creating those tables here would win the
 * `IF NOT EXISTS` race and leave the sync inserting a `branch` column that
 * doesn't exist — so provisioning deliberately leaves the database empty and
 * only grants the rights the sync needs to build it.
 *
 * Returns the generated credentials so they can be stored against the company.
 */
export async function provisionCompanyDatabase(
  dbName: string,
): Promise<{ role: string; password: string }> {
  await ensureDatabase(dbName);
  const role = roleNameFor(dbName);
  const password = crypto.randomBytes(24).toString("base64url");
  await grantScopedRole(dbName, role, password);
  return { role, password };
}

/**
 * Give a company a Postgres login that can reach **only** its own database.
 *
 * Postgres grants CONNECT on a new database to PUBLIC by default, so creating a
 * role is not enough on its own — without the REVOKE below, every client's
 * credential could open every other client's database. `lockDownDatabase` is
 * therefore the security-critical half of this function.
 */
async function grantScopedRole(
  dbName: string,
  role: string,
  password: string,
): Promise<void> {
  assertDbName(dbName);
  assertDbName(role);
  const admin = adminDb();

  const exists = (await admin`
    SELECT 1 FROM pg_roles WHERE rolname = ${role} LIMIT 1
  `) as unknown[];
  // Passwords are quoted as a literal, and the generated value is base64url, so
  // it cannot contain a quote; identifiers are already restricted to [a-z0-9_].
  if (exists.length === 0) {
    await admin(
      `CREATE ROLE "${role}" WITH LOGIN PASSWORD '${password}'`,
    );
  } else {
    await admin(`ALTER ROLE "${role}" WITH PASSWORD '${password}'`);
  }

  await lockDownDatabase(dbName, role);

  // Table-level rights have to be granted from inside the database. CREATE is
  // required because the till's CloudSync builds its own tables on first push.
  const sql = companyDb(dbName);
  for (const statement of [
    `GRANT USAGE, CREATE ON SCHEMA public TO "${role}"`,
    `GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO "${role}"`,
    `GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO "${role}"`,
    // So tables the sync adds later are readable by the portal's owner role
    // without re-granting on every new product version.
    `ALTER DEFAULT PRIVILEGES IN SCHEMA public
       GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO "${role}"`,
    `ALTER DEFAULT PRIVILEGES IN SCHEMA public
       GRANT USAGE, SELECT ON SEQUENCES TO "${role}"`,
  ]) {
    await sql(statement);
  }
}

/**
 * Revoke the default PUBLIC CONNECT on a database and grant it back to one
 * role. Also used on `theye_control`, which no client role may ever open.
 */
export async function lockDownDatabase(
  dbName: string,
  role?: string,
): Promise<void> {
  assertDbName(dbName);
  const admin = adminDb();
  await admin(`REVOKE CONNECT ON DATABASE "${dbName}" FROM PUBLIC`);
  if (role) {
    assertDbName(role);
    await admin(`GRANT CONNECT ON DATABASE "${dbName}" TO "${role}"`);
  }
}

// ---------------------------------------------------------------------------
// Lookups
// ---------------------------------------------------------------------------

/**
 * Resolve a sign-in identifier. The control apps present a single "Manager
 * username" field, so either the username or the e-mail is accepted; both are
 * globally unique, case-insensitively.
 */
export async function findAccountByIdentifier(
  identifier: string,
): Promise<(Account & { company: Company }) | null> {
  const id = identifier.trim().toLowerCase();
  const rows = (await controlDb()`
    SELECT a.id, a.company_id, a.email, a.username, a.password_hash, a.role,
           a.status,
           c.id AS c_id, c.slug, c.name, c.product, c.db_name,
           c.subscription_until, c.login_image,
           c.status AS c_status, c.created_at
    FROM accounts a
    JOIN companies c ON c.id = a.company_id
    WHERE lower(a.username) = ${id} OR lower(a.email) = ${id}
    LIMIT 1
  `) as Record<string, unknown>[];
  const r = rows[0];
  if (!r) return null;
  return {
    id: Number(r.id),
    company_id: Number(r.company_id),
    email: String(r.email),
    username: String(r.username),
    password_hash: String(r.password_hash),
    role: String(r.role),
    status: String(r.status),
    company: {
      id: Number(r.c_id),
      slug: String(r.slug),
      name: String(r.name),
      product: String(r.product),
      db_name: String(r.db_name),
      status: String(r.c_status),
      subscription_until: r.subscription_until
        ? String(r.subscription_until)
        : null,
      login_image: r.login_image ? String(r.login_image) : null,
      created_at: String(r.created_at),
    },
  };
}

export async function recordLogin(
  accountId: number,
  surface: "desktop" | "web" | null = null,
): Promise<void> {
  // Which surface, as well as when. An owner asking "is Grace working?" wants
  // to know whether she is at her counter or on her phone, and one timestamp
  // cannot answer that — nsb keeps the two apart for the same reason.
  if (surface === "desktop") {
    await controlDb()`
      UPDATE accounts
         SET last_login_at = now(), desktop_last_seen_at = now()
       WHERE id = ${accountId}
    `;
    return;
  }
  if (surface === "web") {
    await controlDb()`
      UPDATE accounts
         SET last_login_at = now(), web_last_seen_at = now()
       WHERE id = ${accountId}
    `;
    return;
  }
  await controlDb()`
    UPDATE accounts SET last_login_at = now() WHERE id = ${accountId}
  `;
}

export async function audit(
  actor: string,
  action: string,
  detail = "",
): Promise<void> {
  try {
    await controlDb()`
      INSERT INTO portal_audit (actor, action, detail)
      VALUES (${actor}, ${action}, ${detail})
    `;
  } catch {
    // Auditing must never block a sign-in or a sign-up.
  }
}

// ---------------------------------------------------------------------------
// Sign-up
// ---------------------------------------------------------------------------

export interface SignupInput {
  licenseKey: string;
  companyName: string;
  email: string;
  username: string;
  /** Already run through [hashPassword] — this function never sees plaintext. */
  passwordHash: string;
}

/**
 * Redeem a license key and create the company, its database and the first
 * (manager) account.
 *
 * Signup is key-gated on purpose: this portal fronts real companies' books, so
 * accounts exist only for buyers 7VoidLabs has issued a key to. The key also
 * carries the product, which is how the dashboard knows which download and
 * which control app apply.
 */
export async function signup(
  input: SignupInput,
): Promise<{ company: Company; accountId: number }> {
  const sql = controlDb();

  const keyRows = (await sql`
    SELECT key, product, company_id, redeemed_at, expires_at
    FROM license_keys WHERE key = ${input.licenseKey} LIMIT 1
  `) as Record<string, unknown>[];
  const key = keyRows[0];
  if (!key) throw new SignupError("That license key is not recognised.");
  if (key.redeemed_at) {
    throw new SignupError("That license key has already been used.");
  }
  if (key.expires_at && new Date(String(key.expires_at)) < new Date()) {
    throw new SignupError("That license key has expired.");
  }

  const taken = (await sql`
    SELECT 1 FROM accounts
    WHERE lower(email) = ${input.email.toLowerCase()}
       OR lower(username) = ${input.username.toLowerCase()}
    LIMIT 1
  `) as unknown[];
  if (taken.length > 0) {
    throw new SignupError(
      "That e-mail or username is already registered.",
      409,
    );
  }

  const product = String(key.product);
  // The key's expiry becomes the company's subscription. After this the key is
  // spent and its date is history; the company's is the one that matters.
  const subscriptionUntil = key.expires_at ? String(key.expires_at) : null;
  const { slug, dbName } = await allocateNames(sql, input.companyName);

  // The client's database is built before the company row is committed, so a
  // successful signup always has somewhere for the till to sync to.
  //
  // Two shapes, and which one you get depends on whether NEON_API_KEY is set.
  // With it, this company gets its own Neon project — its own billing, its own
  // backups, and something that can be handed over or deleted whole. Without
  // it, a database inside the shared project, which is what every company
  // created before this has and what a development environment uses.
  //
  // A key that is present and *wrong* fails the signup rather than falling
  // back. Quietly putting a paying customer into the shared project is the
  // kind of mistake nobody notices until they ask for their data.
  let role = "";
  let password = "";
  let sealedUrl: string | null = null;
  let neonProjectId: string | null = null;

  if (neonConfigured()) {
    const project = await createCompanyProject(slug);
    neonProjectId = project.projectId;
    sealedUrl = seal(project.connectionUri);
    // A project of their own needs no per-company role: nobody else can reach
    // it, which is the whole reason for the extra cost.
  } else {
    ({ role, password } = await provisionCompanyDatabase(dbName));
  }

  const companyRows = (await sql`
    INSERT INTO companies (slug, name, product, db_name, db_role, db_password,
                           subscription_until, database_url_sealed,
                           neon_project_id)
    VALUES (${slug}, ${input.companyName}, ${product}, ${dbName},
            ${role}, ${password}, ${subscriptionUntil}, ${sealedUrl},
            ${neonProjectId})
    RETURNING id, slug, name, product, db_name, status, subscription_until,
              created_at
  `) as Record<string, unknown>[];
  const company = companyRows[0] as unknown as Company;
  company.id = Number(company.id);

  const accountRows = (await sql`
    INSERT INTO accounts (company_id, email, username, password_hash, role)
    VALUES (${company.id}, ${input.email}, ${input.username},
            ${input.passwordHash}, 'manager')
    RETURNING id
  `) as Record<string, unknown>[];
  const accountId = Number(accountRows[0].id);

  await sql`
    UPDATE license_keys
    SET company_id = ${company.id},
        redeemed_by = ${accountId},
        redeemed_at = now()
    WHERE key = ${input.licenseKey}
  `;

  await audit(input.username, "signup", `${company.name} (${product})`);
  return { company, accountId };
}

/**
 * Pick a free slug/database-name pair, suffixing on collision so two companies
 * with the same trading name can both sign up.
 */
async function allocateNames(
  sql: ReturnType<typeof controlDb>,
  companyName: string,
): Promise<{ slug: string; dbName: string }> {
  const base = slugify(companyName) || "company";
  for (let attempt = 0; attempt < 25; attempt++) {
    const suffix = attempt === 0 ? "" : String(attempt + 1);
    const slug = suffix ? `${base}-${suffix}` : base;
    const dbName = dbNameFor(companyName, suffix);
    const clash = (await sql`
      SELECT 1 FROM companies
      WHERE slug = ${slug} OR db_name = ${dbName} LIMIT 1
    `) as unknown[];
    if (clash.length === 0) return { slug, dbName };
  }
  throw new SignupError(
    "Could not allocate a workspace for that company name.",
    500,
  );
}
