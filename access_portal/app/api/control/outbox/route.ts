import { NextRequest, NextResponse } from "next/server";

import { controlDb } from "@/lib/db";
import { currentClaims } from "@/lib/auth";
import { hostCompanyMismatch } from "@/lib/host";
import { pending } from "@/lib/commands";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

/**
 * GET /api/control/outbox -> what has been asked for and not yet collected.
 *
 * A record entered from the web is not in the mirror until the counter machine
 * has written it and pushed it back, which can be minutes on a shop connection
 * and hours on one that is off. Without this the entry is simply absent from
 * the list, and absent reads as failed: somebody records the same expense
 * three times waiting for one of them to appear.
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
    return NextResponse.json(await pending(controlDb(), claims.cid));
  } catch (e) {
    console.error("control/outbox failed", e);
    return NextResponse.json(
      { error: "Portal could not read the outbox" },
      { status: 500 },
    );
  }
}
