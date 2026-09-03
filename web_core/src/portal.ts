/**
 * How a product web reaches its company's data.
 *
 * The browser talks only to its own product web; the product web's server
 * talks to `access_portal`. No product web ever holds a database credential —
 * the same reasoning that took the tills off Postgres, applied to thirteen
 * more places that would otherwise each hold one.
 *
 * ```
 * browser ──first-party cookie──▶ pharma web (server) ──Bearer──▶ portal ──▶ Neon
 * ```
 *
 * **Why the browser does not call the portal itself.** The portal's session
 * cookie is `SameSite=Lax`, which a browser sends on a top-level navigation
 * and *not* on a cross-site `fetch`. A page at `acme.pharma.7void.uk` calling
 * `portal.theye.7void.uk` would simply arrive unauthenticated. Fixing that from
 * the other end means `SameSite=None` plus CORS with credentials — weakening
 * the portal for every caller in order to serve this one. Going through our
 * own server needs no portal change at all: `currentClaims` already reads a
 * bearer header first, which is how the control apps authenticate.
 */

/** What the portal answered with when it refused. */
export class PortalError extends Error {
  readonly status: number;
  constructor(message: string, status: number) {
    super(message);
    this.name = "PortalError";
    this.status = status;
  }
}

/**
 * The portal's base address, and the reason it is per-company.
 *
 * Calls go to the company's **own** portal subdomain rather than the apex, so
 * `hostCompanyMismatch` still fires and the subdomain stays a boundary rather
 * than a label. Calling the apex would quietly switch that check off — it
 * returns "not a company" for the front door — and nothing would look wrong.
 */
export function portalOrigin(slug: string | null | undefined): string {
  const base = process.env.PORTAL_ORIGIN || "https://portal.theye.7void.uk";
  if (!slug) return base;
  const url = new URL(base);
  // A host that is already a subdomain of the portal is left alone: this is
  // what a local `http://localhost:3000` or a preview deployment looks like,
  // and prefixing it would name a host that does not resolve.
  if (url.hostname === "localhost" || url.hostname.endsWith(".vercel.app")) {
    return base;
  }
  url.hostname = `${slug}.${url.hostname}`;
  return url.origin;
}

export interface PortalSession {
  /** The portal token, as minted by `/api/auth/login`. */
  token: string;
  /** The company slug, which decides the address the call is made to. */
  slug: string;
}

/**
 * One call to the portal, as the signed-in person.
 *
 * `cache: "no-store"` on every read because these are somebody's live takings.
 * A dashboard that quietly serves last hour's figure from a cache is the kind
 * of wrong that gets believed.
 */
export async function portalFetch<T>(
  path: string,
  session: PortalSession,
  init: RequestInit = {},
): Promise<T> {
  const res = await fetch(`${portalOrigin(session.slug)}${path}`, {
    ...init,
    cache: "no-store",
    headers: {
      ...(init.headers ?? {}),
      authorization: `Bearer ${session.token}`,
    },
  });

  if (!res.ok) {
    let message = `The portal returned ${res.status}`;
    try {
      const body = (await res.json()) as { error?: string };
      if (body.error) message = body.error;
    } catch {
      // A gateway error page rather than JSON. The status is the whole story.
    }
    throw new PortalError(message, res.status);
  }
  return (await res.json()) as T;
}

/** `?branch=` when a campus or till is picked, nothing when it is not. */
function branchQuery(branch?: string | null): string {
  return branch ? `?branch=${encodeURIComponent(branch)}` : "";
}

/**
 * A record list. Rows come back as `SELECT *`, so the caller renders whatever
 * columns arrive — the portal stays product-agnostic and so does this.
 */
export function resource<Row = Record<string, unknown>>(
  name: string,
  session: PortalSession,
  branch?: string | null,
): Promise<Row[]> {
  return portalFetch<Row[]>(
    `/api/control/${name}${branchQuery(branch)}`,
    session,
  );
}

/**
 * The dashboard numbers.
 *
 * Typed as a partial record on purpose: which keys arrive depends on which
 * tables the company's database has, which is what stops a school being told
 * how much stock is low. A caller that assumes a key is present is a caller
 * that will render `NaN` for somebody.
 */
export type Summary = Partial<{
  salesToday: number;
  salesWeek: number;
  expensesMonth: number;
  loansOutstanding: number;
  lowStock: number;
  onShift: number;
  pupilsOnRoll: number;
}>;

export function summary(
  session: PortalSession,
  branch?: string | null,
): Promise<Summary> {
  return portalFetch<Summary>(
    `/api/control/summary${branchQuery(branch)}`,
    session,
  );
}

export interface TrialBalanceRow {
  code: string;
  name: string;
  kind: string;
  debit: number;
  credit: number;
  balance: number;
}

export interface Books {
  revenue: number;
  costOfSales: number;
  expenses: number;
  vatCollected: number;
  receivables: number;
  cash: number;
  trialBalance: TrialBalanceRow[];
}

export function books(
  session: PortalSession,
  branch?: string | null,
): Promise<Books> {
  return portalFetch<Books>(`/api/control/books${branchQuery(branch)}`, session);
}

export interface ArrearsPupil {
  id: number;
  admissionNo: string;
  name: string;
  className: string;
  charged: number;
  paid: number;
  owed: number;
}

export interface Arrears {
  pupils: ArrearsPupil[];
  totalOwed: number;
  owing: number;
}

export function arrears(
  session: PortalSession,
  branch?: string | null,
): Promise<Arrears> {
  return portalFetch<Arrears>(
    `/api/control/arrears${branchQuery(branch)}`,
    session,
  );
}

/** The campuses, tills or blocks that have synced. Empty before the first push. */
export function branches(
  session: PortalSession,
): Promise<{ id: string; name: string }[]> {
  return portalFetch(`/api/control/branches`, session);
}

/**
 * Which resources this company's database can actually answer, already
 * filtered by the caller's role.
 *
 * A sidebar built from this shows the tabs that mean something. The
 * alternative — every product's web carrying a hard-coded list — discovers the
 * truth as a 404 in front of a person.
 */
export function availableResources(session: PortalSession): Promise<string[]> {
  return portalFetch<string[]>(`/api/control/resources`, session);
}

// --------------------------------------------------------------- writing

/** A counter machine, as the portal knows it. */
export interface Machine {
  machineId: string;
  name: string;
  site: string;
  lastSeenAt: string | null;
}

/**
 * The machines a command can be addressed to.
 *
 * Separate from [branches], which lists the sites that have *pushed rows*. A
 * machine bound this morning that has not synced yet has no branch at all, and
 * it is exactly the machine somebody needs to reach when they are working out
 * why it has not.
 */
export function machines(session: PortalSession): Promise<Machine[]> {
  return portalFetch<Machine[]>(`/api/control/machines`, session);
}

/** An instruction queued for a counter machine and not yet collected. */
export interface Waiting {
  id: number;
  command: string;
  description: string;
  machineId: string | null;
  createdAt: string;
}

/**
 * What has been asked for and has not reached a counter yet.
 *
 * Shown beside the records so an entry made here is visibly *pending* rather
 * than missing. It is not in the mirror until the machine that owns the id
 * space has written it and pushed it back, and absent reads as failed —
 * somebody records the same expense three times waiting for one to appear.
 */
export function outbox(session: PortalSession): Promise<Waiting[]> {
  return portalFetch<Waiting[]>(`/api/control/outbox`, session);
}

/**
 * Ask a counter machine to do something.
 *
 * The write half. Everything else in this file is a GET, which is what made
 * the webs somewhere to watch a business rather than run one.
 */
export function command(
  session: PortalSession,
  body: Record<string, unknown>,
): Promise<Waiting & { ok: true }> {
  return portalFetch(`/api/control/command`, session, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
}
