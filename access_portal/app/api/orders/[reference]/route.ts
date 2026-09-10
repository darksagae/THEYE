import { NextRequest, NextResponse } from "next/server";

import { orderByReference } from "@/lib/orders";

export const runtime = "nodejs";

/**
 * GET /api/orders/THEYE-ORD-XXXXXXXX
 *
 * Looking a purchase up again — the buyer who closed the tab before writing
 * the key down, which is the single most predictable thing that happens after
 * a self-serve checkout.
 *
 * The reference is the credential. That is a deliberate trade: it is 8
 * characters of CSPRNG out of a 32-letter alphabet, it is only useful before
 * the key is redeemed, and a key redeems exactly once. Requiring a sign-in
 * instead would mean requiring an account, which is the thing this order
 * exists to let them create.
 */
export async function GET(
  _req: NextRequest,
  { params }: { params: Promise<{ reference: string }> },
) {
  const { reference } = await params;
  const order = await orderByReference(reference.trim().toUpperCase());
  if (!order) {
    return NextResponse.json({ error: "No such order." }, { status: 404 });
  }
  return NextResponse.json({
    reference: order.reference,
    product: order.product,
    companyName: order.company_name,
    status: order.status,
    licenseKey: order.license_key,
    amount: Number(order.amount),
    currency: order.currency,
    createdAt: order.created_at,
  });
}
