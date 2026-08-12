import { NextRequest, NextResponse } from "next/server";

import { companyDb, type Sql } from "@/lib/db";
import { currentClaims } from "@/lib/auth";
import { overview, books, isMissingTable } from "@/lib/reports";

export const runtime = "nodejs";

/**
 * GET /api/control/{resource} — every read the control apps make, behind a
 * bearer token from /api/control/login.
 *
 *   summary    -> live Home overview
 *   books      -> P&L, VAT, debtors, cash, trial balance
 *   sales | inventory | loans | expenses | shifts | audit -> recent rows
 *
 * Record lists use SELECT * so the portal stays schema-agnostic across the
 * products (e.g. pharma carries batch_no, the others don't); the Records tab
 * renders whatever columns come back.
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

  /** Table, newest-first column, and row cap for each record list. */
  const LISTS: Record<string, { table: string; order: string; limit: number }> = {
    sales: { table: "sales", order: "at", limit: 200 },
    inventory: { table: "products", order: "name", limit: 500 },
    loans: { table: "loans", order: "at", limit: 200 },
    expenses: { table: "expenses", order: "at", limit: 200 },
    shifts: { table: "shifts", order: "login_at", limit: 200 },
    audit: { table: "audit_log", order: "at", limit: 300 },
  };

  try {
    const sql = companyDb(claims.db);
    if (resource === "summary") return NextResponse.json(await overview(sql));
    if (resource === "books") return NextResponse.json(await books(sql));

    const list = LISTS[resource];
    if (!list) {
      return NextResponse.json(
        { error: `unknown resource '${resource}'` },
        { status: 404 },
      );
    }
    return NextResponse.json(await readList(sql, list));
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
 * Read one record list with `SELECT *` so the portal stays product-agnostic —
 * Pharma carries `batch_no`, Produce keeps truck ledgers, and the control app
 * renders whatever columns come back.
 *
 * The ordering column is best-effort: a product whose table lacks it still gets
 * its rows, just unordered, rather than a failed screen.
 */
async function readList(
  sql: Sql,
  list: { table: string; order: string; limit: number },
) {
  // Identifiers come from the hard-coded LISTS map above, never from the caller.
  const base = `SELECT * FROM "${list.table}"`;
  try {
    return await sql(
      `${base} ORDER BY "${list.order}" DESC LIMIT ${list.limit}`,
    );
  } catch (e) {
    if (isMissingTable(e)) throw e; // handled by the caller as "no data yet"
    return await sql(`${base} LIMIT ${list.limit}`);
  }
}
