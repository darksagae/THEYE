import { NextRequest, NextResponse } from "next/server";

import { answerAndReset, questionFor } from "@/lib/recovery";

export const dynamic = "force-dynamic";

/**
 * POST /api/auth/recover
 *   { identifier }                          -> { question }
 *   { identifier, answer, newPassword }     -> { username }
 *
 * One route with two steps, because they are one conversation: somebody who
 * cannot get in gives the email they signed up with, is asked their question,
 * and answers it. What comes back is their **username** as well as a working
 * password — which is the point, since the username is usually the half that
 * went missing first.
 *
 * Both steps are deliberately vague about accounts that do not exist, are not
 * active, or never had a question set: they get one message, so this cannot be
 * used to ask which email addresses have accounts here.
 */
export async function POST(req: NextRequest) {
  let body: { identifier?: string; answer?: string; newPassword?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const identifier = String(body.identifier ?? "").trim();
  if (!identifier) {
    return NextResponse.json(
      { error: "Enter the email address you signed up with" },
      { status: 400 },
    );
  }

  const answer = String(body.answer ?? "");
  const newPassword = String(body.newPassword ?? "");

  try {
    // Step one: what is the question?
    if (!answer && !newPassword) {
      const result = await questionFor(identifier);
      return result.ok
        ? NextResponse.json({ question: result.question })
        : NextResponse.json({ error: result.error }, { status: 400 });
    }

    if (!answer || !newPassword) {
      return NextResponse.json(
        { error: "Answer the question and choose a new password" },
        { status: 400 },
      );
    }

    // Step two: answer it, and get back in.
    const result = await answerAndReset(identifier, answer, newPassword);
    if (!result.ok) {
      return NextResponse.json(
        { error: result.error, attemptsRemaining: result.attemptsRemaining },
        { status: 400 },
      );
    }
    return NextResponse.json({
      username: result.username,
      message:
        `Your username is ${result.username}. ` +
        `Sign in with it and your new password.`,
    });
  } catch (e) {
    console.error("auth/recover failed", e);
    return NextResponse.json({ error: "Request failed" }, { status: 500 });
  }
}
