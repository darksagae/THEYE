import { NextRequest, NextResponse } from "next/server";

import { companyDbFor, type Sql } from "@/lib/db";
import { currentClaims } from "@/lib/auth";
import { hostCompanyMismatch } from "@/lib/host";
import {
  overview,
  books,
  branches,
  arrears,
  isMissingTable,
} from "@/lib/reports";

export const runtime = "nodejs";

/**
 * Table, newest-first column, and row cap for each record list.
 *
 * `tables` is a list of candidates rather than one name, and the first that
 * exists in this company's database wins. That is what makes one portal serve
 * thirteen products without knowing which one it is talking to: a company
 * database holds exactly one product's tables, so at most one candidate can
 * ever match.
 *
 * This map used to be pharmacy-shaped, and three of `produce_system`'s four
 * control tabs asked for `offloading`, `onloading` and `trucks` — none of
 * which were here. They returned 404 and could not have worked however good
 * the sync got. Two of them are not tables at all: `trucks.kind` says which.
 */
type ListSpec = {
  /** Candidate tables, in order. The first that exists is used. */
  tables: string[];
  /** Newest-first column. Best effort — a table without it still returns rows. */
  order: string;
  limit: number;
  /** A fixed filter, for a resource that is one slice of a table. */
  where?: { column: string; equals: string };
};

/**
 * Resources only a manager may read.
 *
 * Deliberately short, and deliberately *not* a copy of any one product's
 * sidebar. The pharmacy hides seven tabs from a dispenser — inventory and
 * purchase orders among them — but a produce clerk is meant to see the stock
 * list, and enforcing the pharmacy's rule here would take it away from them.
 *
 * What is on this list is what is manager-only in every product that has it:
 * the books, the journal behind them, the money going out, the arrears, and
 * the record of who did what. A product's own sidebar narrows further; that
 * narrowing is a nav decision made in the product's web, and this is the
 * boundary that holds when somebody skips the nav and asks for the URL.
 */
const MANAGER_ONLY = new Set([
  "books",
  "journal",
  "expenses",
  "audit",
  "arrears",
]);

/** The desktop's `Session.isManager`, as the portal sees it. */
function isManager(role: string): boolean {
  return role === "manager" || role === "owner" || role === "admin";
}

const LISTS: Record<string, ListSpec> = {
  // ---- every product, from PosCoreSchema ------------------------------
  expenses: { tables: ["expenses"], order: "at", limit: 200 },
  shifts: { tables: ["shifts"], order: "login_at", limit: 200 },
  audit: { tables: ["audit_log"], order: "at", limit: 300 },
  drawer: { tables: ["drawer_reconciliations"], order: "at", limit: 200 },
  journal: { tables: ["journal_entries"], order: "at", limit: 300 },

  // ---- the till family ------------------------------------------------
  sales: { tables: ["sales"], order: "at", limit: 200 },
  inventory: { tables: ["products", "commodity_catalog"], order: "name", limit: 500 },
  loans: { tables: ["loans"], order: "at", limit: 200 },
  // What was actually in a sale, and how it was paid for. A Sales Ledger that
  // can only show a total is a list of numbers; the lines are the record.
  "sale-items": { tables: ["sale_items"], order: "id", limit: 1000 },
  "sale-payments": { tables: ["sale_payments"], order: "id", limit: 1000 },
  "purchase-orders": { tables: ["purchase_orders"], order: "id", limit: 200 },
  returns: { tables: ["returns"], order: "at", limit: 200 },

  // ---- agri_pos and supermarket_pos -----------------------------------
  //
  // The till family plus what agri keeps that a pharmacy does not: a
  // commodity catalogue, and a log of who changed a price.
  "stock-moves": { tables: ["stock_moves"], order: "at", limit: 500 },
  "price-changes": { tables: ["product_changes"], order: "at", limit: 300 },
  "loan-payments": { tables: ["loan_payments"], order: "at", limit: 300 },

  // ---- produce_system -------------------------------------------------
  //
  // `offloading` and `onloading` are not tables. They are `trucks` split by
  // its `kind` column, which is exactly why asking for them 404'd.
  trucks: { tables: ["trucks"], order: "started_at", limit: 200 },
  offloading: {
    tables: ["trucks"],
    order: "started_at",
    limit: 200,
    where: { column: "kind", equals: "offloading" },
  },
  onloading: {
    tables: ["trucks"],
    order: "started_at",
    limit: 200,
    where: { column: "kind", equals: "onloading" },
  },

  // A truck's load, weighed bag by bag. This is the yard's whole record —
  // it has no journal and no till.
  "bag-weights": { tables: ["bag_weights"], order: "id", limit: 1000 },

  // ---- restaurant_manager ---------------------------------------------
  orders: { tables: ["orders"], order: "opened_at", limit: 200 },
  menu: { tables: ["menu_items"], order: "name", limit: 500 },
  // `tables_` carries the trailing underscore the product gave it: "tables"
  // is a reserved-enough word that its own schema avoided it.
  "dining-tables": { tables: ["tables_"], order: "id", limit: 200 },
  "order-items": { tables: ["order_items"], order: "id", limit: 1000 },
  "order-payments": { tables: ["order_payments"], order: "id", limit: 500 },

  // ---- property_manager -----------------------------------------------
  properties: { tables: ["properties"], order: "name", limit: 200 },
  charges: { tables: ["rent_charges"], order: "raised_at", limit: 500 },
  "late-fees": { tables: ["late_fee_rules"], order: "id", limit: 100 },
  tenants: { tables: ["tenants"], order: "name", limit: 500 },
  units: { tables: ["units"], order: "label", limit: 500 },
  leases: { tables: ["leases"], order: "started_on", limit: 500 },
  rent: { tables: ["rent_payments"], order: "at", limit: 200 },
  maintenance: { tables: ["maintenance_tickets"], order: "raised_at", limit: 200 },

  // ---- membership_manager ---------------------------------------------
  "check-ins": { tables: ["check_ins"], order: "at", limit: 500 },
  holds: { tables: ["member_holds"], order: "id", limit: 200 },
  members: { tables: ["members"], order: "name", limit: 500 },
  plans: { tables: ["plans"], order: "name", limit: 100 },
  subscriptions: { tables: ["subscriptions"], order: "ends_on", limit: 500 },
  payments: { tables: ["payments"], order: "at", limit: 200 },

  // ---- the school family ----------------------------------------------
  students: { tables: ["students"], order: "name", limit: 1000 },
  // Without these a pupil's class is an integer and a fee is unexplained.
  classes: { tables: ["classes"], order: "sort_order", limit: 200 },
  subjects: { tables: ["subjects"], order: "name", limit: 200 },
  "fee-items": { tables: ["fee_items"], order: "id", limit: 500 },
  // Ordered by day then period, which is the only order a timetable reads in.
  timetable: { tables: ["timetable"], order: "day", limit: 1000 },
  fees: { tables: ["fee_payments"], order: "at", limit: 300 },
  marks: { tables: ["marks", "component_scores"], order: "id", limit: 1000 },
  attendance: { tables: ["attendance"], order: "id", limit: 1000 },
  enrolments: { tables: ["enrolments"], order: "id", limit: 1000 },
  // campus_manager's academic structure, faculty down to course.
  faculties: { tables: ["faculties"], order: "name", limit: 100 },
  departments: { tables: ["departments"], order: "name", limit: 200 },
  programmes: { tables: ["programmes"], order: "name", limit: 200 },
  courses: { tables: ["courses"], order: "name", limit: 500 },
  semesters: { tables: ["semesters"], order: "id", limit: 100 },
  intakes: { tables: ["intakes"], order: "id", limit: 100 },
  // secondary_manager's, which is a different shape again.
  terms: { tables: ["terms"], order: "id", limit: 100 },
  teachers: { tables: ["teachers"], order: "name", limit: 200 },
  combinations: { tables: ["combinations"], order: "id", limit: 100 },
  "project-work": { tables: ["project_work"], order: "id", limit: 500 },
  periods: { tables: ["periods"], order: "id", limit: 100 },
  components: {
    tables: ["assessment_components"],
    order: "id",
    limit: 200,
  },
  "grade-bands": { tables: ["grade_bands", "grade_scales"], order: "id", limit: 200 },

  // ---- car_sales_system ------------------------------------------------
  //
  // The URA tax tables are absent on purpose, as they are from this product's
  // own allowlist: a rate card the same for every dealership in the country,
  // tens of thousands of rows, and not a record of anything a dealership did.
  vehicles: { tables: ["vehicles"], order: "id", limit: 500 },
  customers: { tables: ["customers"], order: "id", limit: 500 },
  invoices: { tables: ["invoices"], order: "id", limit: 300 },
  "invoice-items": { tables: ["invoice_items"], order: "id", limit: 1000 },
  "demand-letters": { tables: ["demand_letters"], order: "id", limit: 200 },
  reminders: { tables: ["payment_reminders"], order: "id", limit: 300 },

  // ---- social_manager --------------------------------------------------
  //
  // `channels` is absent on purpose. It never reaches the cloud — it holds the
  // OAuth account linkage — so a resource for it could only ever return
  // nothing, and offering one would suggest otherwise.
  posts: { tables: ["posts"], order: "created_at", limit: 300 },
  schedule: { tables: ["targets"], order: "scheduled_for", limit: 500 },
  media: { tables: ["media"], order: "id", limit: 500 },
  metrics: { tables: ["metrics"], order: "captured_at", limit: 1000 },
};

/**
 * GET /api/control/{resource} — every read the control apps make, behind a
 * bearer token from /api/control/login.
 *
 *   summary    -> live Home overview
 *   books      -> P&L, VAT, debtors, cash, trial balance
 *   anything in LISTS -> recent rows
 *
 * Record lists use SELECT * so the portal stays schema-agnostic across the
 * products (pharma carries batch_no, produce keeps truck ledgers); the Records
 * tab renders whatever columns come back.
 *
 * The database read is taken from the signed token's `db` claim, never from
 * anything the caller sends, so a token can only ever read its own company.
 */
export async function GET(
  req: NextRequest,
  { params }: { params: Promise<{ resource: string }> },
) {
  const { resource } = await params;

  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json(
      { error: "Session expired — sign in again" },
      { status: 401 },
    );
  }
  // The subdomain names a company; the token says which company the caller
  // belongs to. Where they disagree the answer is no. The token is still the
  // authority over *what* is read — `claims.db`, never the host — so this can
  // only ever narrow access, which is the only safe direction for a value the
  // caller controls.
  if (hostCompanyMismatch(req, claims.slug)) {
    return NextResponse.json(
      { error: "That sign-in does not belong to this address" },
      { status: 403 },
    );
  }

  // The counter hides the books from a dispenser; so does this. Refused
  // before the database is opened, so a resource nobody may read is not a
  // query somebody can time.
  if (MANAGER_ONLY.has(resource) && !isManager(claims.role)) {
    return NextResponse.json(
      { error: "That needs a manager's account" },
      { status: 403 },
    );
  }

  // ?branch=<id> scopes every read to one till, campus or block of flats;
  // omitted means all of them, which is the owner's view. The value is always
  // bound, never interpolated.
  const branch = req.nextUrl.searchParams.get("branch")?.trim() || null;

  try {
    const sql = await companyDbFor(claims.cid);
    if (resource === "summary") {
      return NextResponse.json(await overview(sql, branch));
    }
    if (resource === "books") {
      return NextResponse.json(await books(sql, branch));
    }
    if (resource === "arrears") {
      return NextResponse.json(await arrears(sql, branch));
    }
    if (resource === "branches") return NextResponse.json(await branches(sql));
    if (resource === "resources") {
      return NextResponse.json(await availableResources(sql, claims.role));
    }

    const list = LISTS[resource];
    if (!list) {
      return NextResponse.json(
        { error: `unknown resource '${resource}'` },
        { status: 404 },
      );
    }
    return NextResponse.json(await readList(sql, list, branch));
  } catch (e) {
    // Before the till's first sync the tables don't exist yet — that's an empty
    // control centre, not a failure.
    if (isMissingTable(e)) return NextResponse.json([]);
    console.error(`control/${resource} failed`, e);
    return NextResponse.json(
      { error: "Portal could not reach the company database" },
      { status: 500 },
    );
  }
}

/**
 * Which resources this company's database can actually answer.
 *
 * A control app that knows this can show the tabs that mean something and hide
 * the rest, rather than every product's app carrying a hard-coded list and
 * discovering the truth as a 404. One round trip, from the catalogue rather
 * than from thirteen guesses.
 */
async function availableResources(sql: Sql, role: string): Promise<string[]> {
  const rows = (await sql(
    `SELECT table_name FROM information_schema.tables
      WHERE table_schema = current_schema()`,
  )) as { table_name: string }[];
  const present = new Set(rows.map((r) => r.table_name));

  const names = Object.entries(LISTS)
    .filter(([, spec]) => spec.tables.some((t) => present.has(t)))
    .map(([name]) => name);

  // The computed reports are not in LISTS because they are not table reads,
  // but a web driving its sidebar off this would otherwise never offer the
  // books — the half of the product this stage exists to put on the web.
  if (present.has("journal_lines")) names.push("summary", "books");
  if (present.has("fee_items") && present.has("students")) names.push("arrears");

  // Filtered by role, so a dispenser's sidebar does not list tabs that answer
  // 403. Offering a door that does not open is worse than not offering it.
  return names
    .filter((r) => !MANAGER_ONLY.has(r) || isManager(role))
    .sort();
}

/**
 * Read one record list with `SELECT *` so the portal stays product-agnostic.
 *
 * Two fallbacks, and they are different things. A missing *table* means try the
 * next candidate — that is how one resource name serves several products. A
 * missing *ordering column* means return the rows unordered rather than fail
 * the screen over a sort.
 */
async function readList(sql: Sql, list: ListSpec, branch?: string | null) {
  let lastMissing: unknown;

  for (const table of list.tables) {
    // Identifiers come from the hard-coded LISTS map above, never from the
    // caller; both filter *values* are bound.
    const clauses: string[] = [];
    const args: string[] = [];
    if (list.where) {
      args.push(list.where.equals);
      clauses.push(`"${list.where.column}" = $${args.length}`);
    }
    if (branch) {
      args.push(branch);
      clauses.push(`"branch" = $${args.length}`);
    }
    const filter = clauses.length ? ` WHERE ${clauses.join(" AND ")}` : "";
    const base = `SELECT * FROM "${table}"${filter}`;

    try {
      return await sql(
        `${base} ORDER BY "${list.order}" DESC LIMIT ${list.limit}`,
        args,
      );
    } catch (e) {
      if (!isMissingTable(e)) {
        // The table is there; only the ordering column is not.
        return await sql(`${base} LIMIT ${list.limit}`, args);
      }
      lastMissing = e;
    }
  }
  // No candidate exists. The caller reads this as "no data yet".
  throw lastMissing;
}
