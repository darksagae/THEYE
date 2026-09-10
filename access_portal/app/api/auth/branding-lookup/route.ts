import { NextRequest, NextResponse } from "next/server";

import { findAccountByIdentifier } from "@/lib/accounts";

export const runtime = "nodejs";

/**
 * POST { identifier, product } -> { companyName, loginImage }
 *
 * The one thing a sign-in page may ask before anybody has signed in: whose
 * picture to show next to the form. Deliberately not a login attempt and not
 * an existence check somebody could script against — every outcome, found or
 * not, wrong product or right, answers with exactly the same two fields
 * (`null` when there is nothing to show), so this endpoint cannot be used to
 * ask which usernames or emails have accounts.
 */
export async function POST(req: NextRequest) {
  let body: Record<string, unknown>;
  try {
    body = (await req.json()) as Record<string, unknown>;
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const identifier = String(body.identifier ?? "").trim();
  const product = String(body.product ?? "").trim();
  const empty = { companyName: null, loginImage: null };
  if (!identifier) return NextResponse.json(empty);

  try {
    const account = await findAccountByIdentifier(identifier);
    if (!account || (product && account.company.product !== product)) {
      return NextResponse.json(empty);
    }
    return NextResponse.json({
      companyName: account.company.name,
      loginImage: account.company.login_image ?? null,
    });
  } catch (e) {
    console.error("auth/branding-lookup failed", e);
    return NextResponse.json(empty);
  }
}
