import { NextRequest, NextResponse } from "next/server";

import { currentClaims } from "@/lib/auth";

export const runtime = "nodejs";

/** GET /api/auth/me — who the current session belongs to. */
export async function GET(req: NextRequest) {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json({ error: "not signed in" }, { status: 401 });
  }
  return NextResponse.json({
    username: claims.sub,
    company: claims.company,
    role: claims.role,
    expiresAt: new Date(claims.exp * 1000).toISOString(),
  });
}
