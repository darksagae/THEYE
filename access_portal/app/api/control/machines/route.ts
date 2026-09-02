import { NextRequest, NextResponse } from "next/server";

import { controlDb } from "@/lib/db";
import { currentClaims } from "@/lib/auth";
import { hostCompanyMismatch } from "@/lib/host";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

/**
 * GET /api/control/machines -> the counter machines that have been bound.
 *
 * Read from the portal's own `machines` table rather than from the company
 * database: a machine that has been bound but has never pushed a row has no
 * branch in the mirror at all, and it is exactly the machine somebody needs to
 * address when they are trying to work out why it has not.
 *
 * Not in `[resource]`'s catalogue for that reason — everything there is a read
 * of the company's own mirrored tables.
 */
export async function GET(req: NextRequest) {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json(
      { error: "Session expired — sign in again" },
      { status: 401 },
    );
  }
  if (hostCompanyMismatch(req, claims.slug)) {
    return NextResponse.json(
      { error: "That sign-in does not belong to this address" },
      { status: 403 },
    );
  }

  try {
    const rows = (await controlDb()(
      `SELECT machine_id, name, site, status, last_seen_at
         FROM machines
        WHERE company_id = $1 AND status = 'active'
        ORDER BY site, name, machine_id`,
      [claims.cid],
    )) as {
      machine_id: string;
      name: string;
      site: string;
      last_seen_at: string | null;
    }[];

    return NextResponse.json(
      rows.map((r) => ({
        machineId: r.machine_id,
        name: r.name || r.machine_id,
        site: r.site,
        lastSeenAt: r.last_seen_at,
      })),
    );
  } catch (e) {
    console.error("control/machines failed", e);
    return NextResponse.json(
      { error: "Portal could not list the machines" },
      { status: 500 },
    );
  }
}
