import { NextRequest, NextResponse } from "next/server";

import { OrderError, checkout } from "@/lib/orders";

export const runtime = "nodejs";

/**
 * POST /api/checkout
 *   { product, companyName, email } -> { reference, licenseKey?, redirectUrl? }
 *
 * The buyer's own door, and the only route here that is deliberately
 * unauthenticated: somebody who has not bought anything yet has no account to
 * sign in with, which is the whole point. What stands in for authentication is
 * the rate limiting in `orders.ts` and, once Pesapal is wired, the payment
 * itself.
 *
 * A fulfilled response carries the license key, which the buyer takes straight
 * to `/signup`. A redirect response carries the gateway's URL instead — they
 * pay, and the key is cut when the confirmation lands.
 */
export async function POST(req: NextRequest) {
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid JSON" }, { status: 400 });
  }

  // Where the gateway sends the buyer back to. Taken from the request's own
  // origin so preview deployments return to themselves rather than to
  // production.
  const origin = req.nextUrl.origin;

  try {
    const result = await checkout({
      product: String(body.product ?? ""),
      companyName: String(body.companyName ?? ""),
      email: String(body.email ?? ""),
      callbackUrl: `${origin}/buy/complete`,
    });
    return NextResponse.json(result);
  } catch (e) {
    if (e instanceof OrderError) {
      return NextResponse.json({ error: e.message }, { status: e.status });
    }
    console.error("checkout failed", e);
    return NextResponse.json(
      { error: "Could not complete the purchase. Please try again." },
      { status: 500 },
    );
  }
}
