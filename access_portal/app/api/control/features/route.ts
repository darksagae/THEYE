import { NextRequest, NextResponse } from "next/server";

import { controlDb } from "@/lib/db";
import { currentClaims, isManager } from "@/lib/auth";
import { hostCompanyMismatch } from "@/lib/host";
import { cleanFeatures } from "@/lib/features";

export const dynamic = "force-dynamic";

/**
 * GET  /api/control/features            -> { features: { name: boolean } }
 * POST /api/control/features { features } -> { features }
 *
 * The control app's half of feature restriction. The tills read the same map
 * through /api/sync/features on their next sync.
 *
 * **Only a manager or owner may change it.** A restriction anyone signed in
 * could lift is not a restriction; and a cashier who could turn their own
 * limits off is exactly who this exists to bound.
 *
 * Saving does not mean it has taken effect. A till applies the map when it
 * next syncs, which for an offline shop can be days — the control app says so
 * rather than implying the change landed on save.
 */
/**
 * The same two checks every control route makes: a live session, and a
 * subdomain that agrees with the token about which company this is.
 */
function caller(req: NextRequest) {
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
  return claims;
}

export async function GET(req: NextRequest) {
  const who = caller(req);
  if (who instanceof NextResponse) return who;

  const sql = controlDb();
  const rows = (await sql`
    SELECT features FROM companies WHERE id = ${who.cid} LIMIT 1
  `) as Array<{ features: unknown }>;
  return NextResponse.json({ features: cleanFeatures(rows[0]?.features) });
}

export async function POST(req: NextRequest) {
  const who = caller(req);
  if (who instanceof NextResponse) return who;

  if (!isManager(who.role)) {
    return NextResponse.json(
      { error: "Only a manager can change what the tills may do." },
      { status: 403 },
    );
  }

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const features = cleanFeatures((body as { features?: unknown })?.features);
  const sql = controlDb();
  await sql`
    UPDATE companies SET features = ${JSON.stringify(features)}::jsonb
    WHERE id = ${who.cid}
  `;
  return NextResponse.json({ features });
}

