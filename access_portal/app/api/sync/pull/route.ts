import { NextRequest, NextResponse } from "next/server";

import { companyDbFor } from "@/lib/db";
import { CREDENTIAL_COLUMNS, SITE_COLUMN } from "@/lib/mirror";
import { requireMachine, touchMachine } from "@/lib/sync-auth";

export const dynamic = "force-dynamic";

/**
 * GET /api/sync/pull?table=<name>&site=<id>&since=<n>&limit=<n>
 *   -> { rows, columns, nextSince }
 *
 * The other direction, which the sync did not have. Two things need it and
 * neither is optional to the product:
 *
 *  * a guest session, which is the whole product pointed at a throwaway
 *    database that has to be filled from somewhere;
 *  * a person coming back to their own machine after working elsewhere, which
 *    is the half of "your data follows you" that is not the push.
 *
 * `site` is what makes the second one work. A person away from their machine
 * writes under the site they are visiting, and their own machine asks for that
 * site's rows by name — so the two never collide and neither has to guess.
 * Omitted, it means this caller's own site, which is what a guest wants.
 */
export async function GET(req: NextRequest) {
  const who = await requireMachine(req);
  if (who instanceof NextResponse) return who;

  const params = req.nextUrl.searchParams;
  const table = (params.get("table") ?? "").trim();
  const site = (params.get("site") ?? "").trim() || who.site;
  const since = Number(params.get("since") ?? 0);
  const limit = Math.min(Math.max(Number(params.get("limit") ?? 500), 1), 1000);

  if (!table) {
    return NextResponse.json({ error: "table is required" }, { status: 400 });
  }

  const sql = await companyDbFor(who.claims.cid);

  try {
    // What the cloud copy actually has. Read rather than assumed, because the
    // caller may be an older or newer build than the one that last pushed —
    // and because it is what lets the credential check below be real.
    const columnRows = (await sql(
      `SELECT column_name FROM information_schema.columns
         WHERE table_schema = 'public' AND table_name = $1
         ORDER BY ordinal_position`,
      [table],
    )) as { column_name: string }[];

    if (columnRows.length === 0) {
      // Nothing has ever pushed this table. Not an error: a company that has
      // just signed up has no tables at all, and a guest signing in there
      // should get an empty product rather than a failure.
      return NextResponse.json({ rows: [], columns: [], nextSince: since });
    }

    const columns = columnRows.map((c) => c.column_name);

    // The same rule as the push, applied on the way out. A table that should
    // never have been stored must not become readable just because some older
    // build managed to store it — and this is the direction that would put it
    // on a machine that is not its owner's.
    const leaking = columns.filter((c) => CREDENTIAL_COLUMNS.has(c));
    if (leaking.length > 0) {
      return NextResponse.json(
        {
          error:
            `Refusing to send ${table}: it has ${leaking.join(", ")}. ` +
            `A table holding credentials does not leave the premises.`,
        },
        { status: 422 },
      );
    }

    // Paged by `id` where there is one, because that is the only ordering the
    // cloud copy is guaranteed to share with the local database. Without one
    // the whole site is returned in one go and `nextSince` stays put — which
    // is right for the small keyless tables (a chart of accounts, a rota) and
    // is the only honest answer for a snapshot.
    const pageable = columns.includes("id");
    const rows = pageable
      ? ((await sql(
          `SELECT * FROM "${table.replaceAll('"', '""')}"
             WHERE "${SITE_COLUMN}" = $1 AND "id" > $2
             ORDER BY "id" LIMIT ${limit}`,
          [site, since],
        )) as Record<string, unknown>[])
      : ((await sql(
          `SELECT * FROM "${table.replaceAll('"', '""')}"
             WHERE "${SITE_COLUMN}" = $1 LIMIT ${limit}`,
          [site],
        )) as Record<string, unknown>[]);

    const nextSince =
      pageable && rows.length > 0 ? Number(rows[rows.length - 1].id) : since;

    await touchMachine(who.claims.cid, who.machineId);
    return NextResponse.json({ rows, columns, nextSince, site });
  } catch (e) {
    console.error(`sync/pull failed for ${table}`, e);
    return NextResponse.json(
      { error: `The portal could not read ${table}` },
      { status: 500 },
    );
  }
}
