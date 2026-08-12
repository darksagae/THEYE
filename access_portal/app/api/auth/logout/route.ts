import { NextResponse } from "next/server";

import { SESSION_COOKIE } from "@/lib/auth";
import { clearedSessionCookie } from "@/lib/session";

export const runtime = "nodejs";

/** POST /api/auth/logout — drop the browser session cookie. */
export async function POST() {
  const res = NextResponse.json({ ok: true });
  res.cookies.set(clearedSessionCookie(SESSION_COOKIE));
  return res;
}
