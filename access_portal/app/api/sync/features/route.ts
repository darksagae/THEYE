import { NextRequest, NextResponse } from "next/server";

import { controlDb } from "@/lib/db";
import { cleanFeatures } from "@/lib/features";
import { requireMachine, touchMachine } from "@/lib/sync-auth";

export const dynamic = "force-dynamic";

/**
 * GET /api/sync/features -> { features: { name: boolean } }
 *
 * Which features this company's tills may use. Set in the control app, read
 * here on every sync, and cached on the till so it keeps working offline —
 * see `Features` in theye_pos for why the offline direction is "keep the last
 * known set" rather than "expire to off".
 *
 * An empty object is a complete answer: it means nothing is restricted. It is
 * *not* an error and must not be treated as one, or a company that has never
 * set a switch would look broken.
 *
 * This restricts what staff can reach on a machine that checks in. It is not a
 * security boundary: the data is on the counter, in a SQLite file, next to the
 * person using it.
 */
export async function GET(req: NextRequest) {
  const who = await requireMachine(req);
  if (who instanceof NextResponse) return who;

  try {
    const sql = controlDb();
    const rows = (await sql`
      SELECT features FROM companies WHERE id = ${who.claims.cid} LIMIT 1
    `) as Array<{ features: unknown }>;

    await touchMachine(who.claims.cid, who.machineId);

    // Coerced through the same rule the control app writes with, so the two
    // ends cannot disagree about what "off" means.
    return NextResponse.json({ features: cleanFeatures(rows[0]?.features) });
  } catch {
    return NextResponse.json(
      { error: "Could not read this company's features." },
      { status: 502 },
    );
  }
}
