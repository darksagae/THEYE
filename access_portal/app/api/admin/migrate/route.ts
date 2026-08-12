import { NextRequest, NextResponse } from "next/server";

import { adminAuthorized } from "@/lib/auth";
import { migrateControlPlane } from "@/lib/accounts";

export const runtime = "nodejs";

/**
 * POST /api/admin/migrate — create/refresh the `theye_control` database.
 *
 * Gated by `ADMIN_SECRET` (sent as `Authorization: Bearer` or `X-Admin-Secret`).
 * Idempotent, so it is safe to re-run after every deploy.
 */
export async function POST(req: NextRequest) {
  if (!adminAuthorized(req)) {
    return NextResponse.json({ error: "not authorized" }, { status: 401 });
  }
  try {
    await migrateControlPlane();
    return NextResponse.json({ ok: true, migrated: "theye_control" });
  } catch (e) {
    console.error("admin/migrate failed", e);
    return NextResponse.json(
      { error: e instanceof Error ? e.message : "migration failed" },
      { status: 500 },
    );
  }
}
