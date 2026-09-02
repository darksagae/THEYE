import { NextRequest, NextResponse } from "next/server";

import { currentClaims, verifyPassword } from "@/lib/auth";
import { findAccountByIdentifier } from "@/lib/accounts";
import { controlDb } from "@/lib/db";
import { hostCompanyMismatch } from "@/lib/host";
import { setSecurityQuestion } from "@/lib/recovery";

export const runtime = "nodejs";

/**
 * Setting the question that recovery asks.
 *
 * Without this the whole recovery flow was a dead end: `setSecurityQuestion`
 * was written and tested and called from nowhere, so every person who clicked
 * "I have forgotten my username or password" was told recovery was not set up
 * — correctly, because nothing could set it up.
 *
 * Two ways in, and they are different rights:
 *
 *   POST { question, answer, password }        — my own, proving I am me
 *   POST { username, question, answer }        — a manager setting somebody's
 *
 * The first asks for the current password even though the caller is already
 * signed in. A recovery question is a way back into an account; somebody who
 * sat down at an unlocked machine must not be able to quietly replace it with
 * one they know the answer to.
 */
export async function POST(req: NextRequest) {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json({ error: "Sign in first" }, { status: 401 });
  }
  if (hostCompanyMismatch(req, claims.slug)) {
    return NextResponse.json(
      { error: "That sign-in does not belong to this address" },
      { status: 403 },
    );
  }

  let body: Record<string, unknown>;
  try {
    body = (await req.json()) as Record<string, unknown>;
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const question = String(body.question ?? "").trim();
  const answer = String(body.answer ?? "").trim();
  const forUser = String(body.username ?? "").trim();

  // Clearing is deliberate and allowed: an administrator taking recovery away
  // from somebody who should not have it sends an empty question.
  if (question && !answer) {
    return NextResponse.json(
      { error: "Give an answer as well as a question." },
      { status: 400 },
    );
  }

  try {
    // ---- a manager setting somebody else's -----------------------------
    if (forUser) {
      if (!isManager(claims.role)) {
        return NextResponse.json(
          { error: "Only a manager can set somebody else's question." },
          { status: 403 },
        );
      }
      const target = await findAccountByIdentifier(forUser);
      // Same company, always. Without this a manager at one company could set
      // the recovery question on an account at another and then use it.
      if (!target || target.company_id !== claims.cid) {
        return NextResponse.json(
          { error: "No such person in this company." },
          { status: 404 },
        );
      }
      await setSecurityQuestion(target.id, question, answer);
      return NextResponse.json({ ok: true, username: target.username });
    }

    // ---- my own --------------------------------------------------------
    const password = String(body.password ?? "");
    const me = (await controlDb()`
      SELECT id, password_hash FROM accounts WHERE id = ${claims.aid} LIMIT 1
    `) as { id: number; password_hash: string }[];
    if (!me[0] || !verifyPassword(password, me[0].password_hash)) {
      return NextResponse.json(
        { error: "That is not your current password." },
        { status: 403 },
      );
    }
    await setSecurityQuestion(me[0].id, question, answer);
    return NextResponse.json({ ok: true, username: claims.sub });
  } catch (e) {
    console.error("auth/security-question failed", e);
    return NextResponse.json(
      { error: "The portal could not save that. Try again." },
      { status: 500 },
    );
  }
}

/**
 * GET — whether the signed-in person has a question set, and what it is.
 *
 * The question itself is not a secret: it is shown to anybody who asks for
 * recovery by email. The answer never leaves the database.
 */
export async function GET(req: NextRequest) {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json({ error: "Sign in first" }, { status: 401 });
  }
  const rows = (await controlDb()`
    SELECT security_question FROM accounts WHERE id = ${claims.aid} LIMIT 1
  `) as { security_question: string | null }[];
  const question = rows[0]?.security_question ?? null;
  return NextResponse.json({ set: !!question, question });
}

function isManager(role: string): boolean {
  return role === "manager" || role === "owner" || role === "admin";
}
