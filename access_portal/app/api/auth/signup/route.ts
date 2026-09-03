import { NextRequest, NextResponse } from "next/server";

import {
  SESSION_COOKIE,
  hashPassword,
  normalizeLicenseKey,
  signWebSession,
} from "@/lib/auth";
import { SignupError, signup } from "@/lib/accounts";
import { sessionCookie } from "@/lib/session";

export const runtime = "nodejs";

/**
 * POST /api/auth/signup
 *   { licenseKey, companyName, email, username, password }
 *
 * Redeems the key, provisions the company's own database, creates the manager
 * account and signs the browser straight in — the same credentials then work in
 * that product's control app.
 */
export async function POST(req: NextRequest) {
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid JSON" }, { status: 400 });
  }

  const licenseKey = normalizeLicenseKey(String(body.licenseKey ?? ""));
  const companyName = String(body.companyName ?? "").trim();
  const email = String(body.email ?? "").trim();
  const username = String(body.username ?? "").trim();
  const password = String(body.password ?? "");

  const problem = validate({ licenseKey, companyName, email, username, password });
  if (problem) return NextResponse.json({ error: problem }, { status: 400 });

  try {
    const { company, accountId } = await signup({
      licenseKey,
      companyName,
      email,
      username,
      passwordHash: hashPassword(password),
    });

    const token = signWebSession({
      sub: username,
      aid: accountId,
      cid: company.id,
      company: company.name,
      slug: company.slug,
      db: company.db_name,
      role: "manager",
    });

    const res = NextResponse.json({
      ok: true,
      companyName: company.name,
      slug: company.slug,
      product: company.product,
    });
    res.cookies.set(sessionCookie(SESSION_COOKIE, token));
    return res;
  } catch (e) {
    if (e instanceof SignupError) {
      return NextResponse.json({ error: e.message }, { status: e.status });
    }
    console.error("auth/signup failed", e);
    return NextResponse.json(
      { error: "Could not complete sign-up. Please try again." },
      { status: 500 },
    );
  }
}

function validate(v: {
  licenseKey: string;
  companyName: string;
  email: string;
  username: string;
  password: string;
}): string | null {
  if (!/^THEYE-[0-9A-Z]{5}-[0-9A-Z]{5}-[0-9A-Z]{5}$/.test(v.licenseKey)) {
    return "Enter the license key in the form THEYE-XXXXX-XXXXX-XXXXX.";
  }
  if (v.companyName.length < 2) return "Enter your company name.";
  if (v.companyName.length > 120) return "That company name is too long.";
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v.email)) {
    return "Enter a valid e-mail address.";
  }
  if (!/^[a-z0-9._-]{3,32}$/i.test(v.username)) {
    return "Username must be 3–32 characters: letters, numbers, dot, dash or underscore.";
  }
  if (v.password.length < 10) {
    return "Use a password of at least 10 characters.";
  }
  if (v.password.length > 200) return "That password is too long.";
  return null;
}
