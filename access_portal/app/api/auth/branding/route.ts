import { NextRequest, NextResponse } from "next/server";

import { isManager, currentClaims } from "@/lib/auth";
import { controlDb } from "@/lib/db";

export const runtime = "nodejs";

/**
 * A company's own sign-in image — the picture shown on the left of its
 * product's sign-in page, next to the form.
 *
 * Stored as a `data:` URI directly on `companies.login_image`; there is no
 * separate upload step or object store. A manager picks a file, the browser
 * reads it, and what gets POSTed here is the same string the browser will
 * later put straight into an `<img src>`.
 */
const MAX_LEN = 400_000; // ~300KB of image, comfortably inside a Postgres text column

export async function GET(req: NextRequest) {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json({ error: "Sign in first" }, { status: 401 });
  }
  const rows = (await controlDb()`
    SELECT login_image FROM companies WHERE id = ${claims.cid} LIMIT 1
  `) as { login_image: string | null }[];
  return NextResponse.json({ loginImage: rows[0]?.login_image ?? null });
}

/**
 * POST { loginImage: string | null } — replace, or clear with null.
 *
 * Manager-only, same rule as everything else that changes what a company's
 * whole staff sees rather than one person's own settings.
 */
export async function POST(req: NextRequest) {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json({ error: "Sign in first" }, { status: 401 });
  }
  if (!isManager(claims.role)) {
    return NextResponse.json(
      { error: "Only a manager can change the sign-in picture." },
      { status: 403 },
    );
  }

  let body: Record<string, unknown>;
  try {
    body = (await req.json()) as Record<string, unknown>;
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const raw = body.loginImage;
  if (raw !== null && typeof raw !== "string") {
    return NextResponse.json(
      { error: "loginImage must be a string or null" },
      { status: 400 },
    );
  }
  if (typeof raw === "string") {
    if (!raw.startsWith("data:image/")) {
      return NextResponse.json(
        { error: "That does not look like an image." },
        { status: 400 },
      );
    }
    if (raw.length > MAX_LEN) {
      return NextResponse.json(
        { error: "That image is too large. Try a smaller picture." },
        { status: 400 },
      );
    }
  }

  try {
    await controlDb()`
      UPDATE companies SET login_image = ${raw} WHERE id = ${claims.cid}
    `;
    return NextResponse.json({ ok: true });
  } catch (e) {
    console.error("auth/branding POST failed", e);
    return NextResponse.json(
      { error: "The portal could not save that. Try again." },
      { status: 500 },
    );
  }
}
