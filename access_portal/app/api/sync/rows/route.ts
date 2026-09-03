import { NextRequest, NextResponse } from "next/server";

import { companyDbFor } from "@/lib/db";
import { MirrorRefused, TableMirror, type TableShape } from "@/lib/mirror";
import { requireMachine, touchMachine } from "@/lib/sync-auth";

export const dynamic = "force-dynamic";

/**
 * POST /api/sync/rows
 *   { table: TableShape, rows: object[], snapshot?: boolean }
 *   -> { written }
 *
 * One batch, one table. The till decides how big a batch is from
 * `rowsPerStatement`, which the same mirror code computes on both sides.
 *
 * The shape travels with every batch rather than being remembered from
 * `/api/sync/tables`. It costs a little bandwidth and buys statelessness: two
 * tills pushing different versions of the same product cannot confuse each
 * other, and a portal restart between the declaration and the batch is not a
 * failure mode anybody has to think about.
 */
export async function POST(req: NextRequest) {
  const who = await requireMachine(req);
  if (who instanceof NextResponse) return who;

  let body: { table?: TableShape; rows?: Record<string, unknown>[]; snapshot?: boolean };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const rows = Array.isArray(body.rows) ? body.rows : [];
  let mirror: TableMirror;
  try {
    mirror = TableMirror.fromShape(body.table as TableShape);
  } catch (e) {
    if (e instanceof MirrorRefused) {
      // 422 rather than 400: the request is well formed, the table is not
      // something the portal will store. The till reports it and moves on.
      return NextResponse.json({ error: e.message }, { status: 422 });
    }
    return NextResponse.json({ error: "Malformed table" }, { status: 400 });
  }

  if (rows.length > mirror.rowsPerStatement) {
    return NextResponse.json(
      {
        error:
          `Batch of ${rows.length} exceeds ${mirror.rowsPerStatement} for ` +
          `this table`,
      },
      { status: 413 },
    );
  }

  const sql = await companyDbFor(who.claims.cid);
  try {
    // A snapshot table has no key to upsert against, so the site's rows are
    // replaced wholesale. The delete and the insert are one batch on purpose:
    // Neon's HTTP driver runs each statement in its own transaction, so the
    // window between them is real, and sending them together is what keeps it
    // to a single round trip rather than two.
    if (body.snapshot === true || mirror.keySource === "snapshot") {
      await sql(mirror.deleteSite(), [who.site]);
    }

    if (rows.length > 0) {
      await sql(mirror.upsert(rows.length), mirror.bind(who.site, rows));
    }
  } catch (e) {
    console.error(`sync/rows failed for ${mirror.table}`, e);
    return NextResponse.json(
      { error: `The portal could not store ${mirror.table}` },
      { status: 500 },
    );
  }

  await touchMachine(who.claims.cid, who.machineId);
  return NextResponse.json({ written: rows.length, site: who.site });
}
