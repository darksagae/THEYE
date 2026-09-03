import { NextRequest, NextResponse } from "next/server";

import { SESSION_COOKIE, signWebSession, verifyPassword } from "@/lib/auth";
import { audit, companyRefusal, findAccountByIdentifier, recordLogin } from "@/lib/accounts";
import { sessionCookie } from "@/lib/session";

export const runtime = "nodejs";

/**
 * POST /api/auth/login  { identifier, password }
 *
 * The browser sign-in. Same accounts the control apps use, so a manager signs
 * in here and in the desktop control centre with one set of credentials.
 */
export async function POST(req: NextRequest) {
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid JSON" }, { status: 400 });
  }

  const identifier = String(body.identifier ?? body.username ?? "").trim();
  const password = String(body.password ?? "");
  if (!identifier || !password) {
    return NextResponse.json(
      { error: "Enter your username and password." },
      { status: 400 },
    );
  }

  try {
    const account = await findAccountByIdentifier(identifier);
    // One message for "no such account" and "wrong password" so the form can't
    // be used to enumerate which companies are registered.
    if (!account || !verifyPassword(password, account.password_hash)) {
      return NextResponse.json(
        { error: "Incorrect username or password." },
        { status: 401 },
      );
    }
    if (account.status !== "active") {
      return NextResponse.json(
        { error: "That account has been disabled. Contact 7VoidLabs." },
        { status: 403 },
      );
    }
    // Suspended, or the subscription lapsed. One function for all three
    // doors: a company refused at the web and served at the till is worse
    // than one refused everywhere, because the owner concludes the web broke.
    const refused = companyRefusal(account.company);
    if (refused) {
      return NextResponse.json({ error: refused }, { status: 403 });
    }

    const token = signWebSession({
      sub: account.username,
      aid: account.id,
      cid: account.company.id,
      company: account.company.name,
      slug: account.company.slug,
      db: account.company.db_name,
      role: account.role,
      product: account.company.product,
    });

    // "web", not nothing. Without the surface this set `last_login_at` and
    // left `web_last_seen_at` null forever, so the browser — the one caller
    // that is unambiguously the web — was the only sign-in that never marked
    // the web presence it exists to demonstrate.
    await recordLogin(account.id, "web");
    await audit(account.username, "web_login", account.company.name);

    const res = NextResponse.json({
      ok: true,
      companyName: account.company.name,
      product: account.company.product,
    });
    res.cookies.set(sessionCookie(SESSION_COOKIE, token));
    return res;
  } catch (e) {
    console.error("auth/login failed", e);
    return NextResponse.json(
      { error: "The portal could not complete sign-in. Try again." },
      { status: 500 },
    );
  }
}
