/**
 * Taking the money, or deciding not to yet.
 *
 * The point of this file is that everything downstream of a payment — issuing
 * the license key, provisioning the company, letting the till connect — is
 * identical whether a shilling actually moved or not. Checkout asks this
 * module for an outcome; `orders.ts` acts on the outcome. Swapping the
 * provider therefore changes this file and nothing else, and the path that was
 * proven end to end before the provider arrived is the same path the first
 * paying customer walks down.
 *
 * `PAYMENTS_PROVIDER` picks between them:
 *
 *   unset / "none"   Hand the key over without charging. What the portal runs
 *                    while Pesapal is still being set up, so the rest of the
 *                    chain can be finished and tested. Every order it writes
 *                    records `provider = 'none'`, so the free ones can be
 *                    told apart from the paid ones for ever after.
 *   "pesapal"        Uganda's own gateway: mobile money and cards in UGX.
 *                    Not wired yet — the shape is here and the credentials
 *                    are not, and it says so rather than pretending.
 */

export type PaymentProvider = "none" | "pesapal";

/**
 * What asking for payment produced.
 *
 * `redirect` is the shape every hosted gateway actually has — the buyer leaves
 * to approve on their phone and comes back — and it is here from the start so
 * that adding Pesapal does not force the checkout route to grow a new branch.
 */
export type PaymentOutcome =
  | { status: "paid"; providerRef: string }
  | { status: "redirect"; url: string; providerRef: string }
  | { status: "failed"; reason: string };

export interface PaymentRequest {
  reference: string;
  amount: number;
  currency: string;
  email: string;
  description: string;
  /** Where the gateway should send the buyer back to. */
  callbackUrl: string;
}

export class PaymentNotConfigured extends Error {}

export function activeProvider(): PaymentProvider {
  const raw = (process.env.PAYMENTS_PROVIDER ?? "none").trim().toLowerCase();
  return raw === "pesapal" ? "pesapal" : "none";
}

/** True while the portal is handing out keys without charging for them. */
export function paymentsSkipped(): boolean {
  return activeProvider() === "none";
}

/**
 * What one license costs, in the smallest unit of [currency].
 *
 * Zero while payment is skipped: an order that charged nothing should say it
 * charged nothing rather than record a price it never collected. Set
 * `LICENSE_PRICE` (and optionally `LICENSE_CURRENCY`) when the gateway goes
 * in.
 */
export function licensePrice(): { amount: number; currency: string } {
  const currency = (process.env.LICENSE_CURRENCY ?? "UGX").trim().toUpperCase();
  if (paymentsSkipped()) return { amount: 0, currency };
  const amount = Number(process.env.LICENSE_PRICE ?? 0);
  if (!Number.isFinite(amount) || amount < 0) {
    throw new PaymentNotConfigured(
      "LICENSE_PRICE is not a valid amount. Set it to the price of one " +
        "license in the smallest unit of LICENSE_CURRENCY.",
    );
  }
  return { amount, currency };
}

export async function requestPayment(
  req: PaymentRequest,
): Promise<PaymentOutcome> {
  switch (activeProvider()) {
    case "none":
      // Not "pretend the card cleared" — there is no card. The order records
      // provider 'none' and this reference, so a free key is always
      // identifiable as one later.
      return { status: "paid", providerRef: "no-payment-configured" };
    case "pesapal":
      return requestPesapal(req);
  }
}

/**
 * Pesapal, when its credentials exist.
 *
 * Left as the one unimplemented branch on purpose. The alternative — guessing
 * at the API and shipping something untested against a live gateway — fails
 * the first time somebody pays, which is the worst possible moment to find
 * out. What it needs: `PESAPAL_CONSUMER_KEY`, `PESAPAL_CONSUMER_SECRET`, an
 * `/api/Auth/RequestToken` call for a bearer token, a registered IPN id, then
 * `/api/Transactions/SubmitOrderRequest`, which answers with the
 * `redirect_url` the buyer is sent to and an `order_tracking_id` to keep as
 * `provider_ref`. Payment then confirms asynchronously at the IPN callback,
 * which is why [PaymentOutcome] has a `redirect` arm.
 */
async function requestPesapal(_req: PaymentRequest): Promise<PaymentOutcome> {
  const key = process.env.PESAPAL_CONSUMER_KEY;
  const secret = process.env.PESAPAL_CONSUMER_SECRET;
  if (!key || !secret) {
    throw new PaymentNotConfigured(
      "PAYMENTS_PROVIDER is set to pesapal, but PESAPAL_CONSUMER_KEY and " +
        "PESAPAL_CONSUMER_SECRET are not set.",
    );
  }
  throw new PaymentNotConfigured(
    "The Pesapal integration is not finished yet. Leave PAYMENTS_PROVIDER " +
      "unset to keep issuing keys without charging.",
  );
}
