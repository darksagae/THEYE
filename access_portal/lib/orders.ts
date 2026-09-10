import crypto from "crypto";

import { generateLicenseKey } from "./auth.ts";
import { controlDb } from "./db.ts";
import { CONTROL_DDL, applyDdl } from "./schema.ts";
import { PRODUCTS, type Product, audit } from "./accounts.ts";
import {
  PaymentNotConfigured,
  activeProvider,
  licensePrice,
  paymentsSkipped,
  requestPayment,
  type PaymentOutcome,
} from "./payments.ts";

/**
 * Buying a THEYE system without a person in the loop.
 *
 * The portal has always been able to issue license keys — `POST
 * /api/admin/keys`, behind `ADMIN_SECRET`. That is 7VoidLabs issuing a key to
 * itself, which then has to reach the buyer somehow: an e-mail, a WhatsApp
 * message, somebody awake. This module is the other door, the one the buyer
 * opens: it takes an order, settles it with whatever payment provider is
 * configured, and hands back the key on the spot.
 *
 * Everything after the key is unchanged — `/signup` redeems it, provisions the
 * company database, creates the manager account and signs the browser in, and
 * the till and control app then work against that company. So this file is the
 * whole of what was missing between "a customer wants to buy" and "a customer
 * is running".
 */

/**
 * Make sure the control plane exists before writing an order into it.
 *
 * Applied here rather than left to `POST /api/admin/migrate` because the
 * migrate route is behind `ADMIN_SECRET`, and a buyer on a freshly deployed
 * portal has no way to ask anybody to run it. Memoised on the promise, so
 * concurrent checkouts on a cold instance wait on one round of DDL rather than
 * racing each other through it, and every later call is free.
 *
 * The whole of `CONTROL_DDL`, not just the order tables, and that is the
 * point: `orders.license_key` is a foreign key onto `license_keys`, so
 * creating the order book on a database that has not been migrated fails with
 * `relation "license_keys" does not exist` — which is what happens on a
 * genuinely empty database, and which no amount of retrying fixes. Applying
 * the full list is what makes "the buyer needs nobody" true on day one rather
 * than only on a database somebody had already prepared. Every statement in it
 * is `IF NOT EXISTS`, so on the normal path — a control plane that already
 * exists — this is a few cheap no-ops once per instance.
 */
let controlReady: Promise<void> | null = null;

function ensureOrders(): Promise<void> {
  if (!controlReady) {
    controlReady = applyDdl(controlDb(), CONTROL_DDL).catch((e) => {
      // Do not memoise a failure: a transient outage during the first checkout
      // after a deploy would otherwise disable buying until the instance is
      // recycled.
      controlReady = null;
      throw e;
    });
  }
  return controlReady;
}

export class OrderError extends Error {
  // Assigned in the body, not as a constructor parameter property, for the
  // same reason SignupError is: `node --test --experimental-strip-types` runs
  // this package's tests and strip-only mode cannot erase one.
  readonly status: number;

  constructor(message: string, status = 400) {
    super(message);
    this.status = status;
  }
}

export interface Order {
  id: number;
  reference: string;
  product: string;
  company_name: string;
  email: string;
  amount: number;
  currency: string;
  provider: string;
  provider_ref: string;
  status: string;
  license_key: string | null;
  created_at: string;
  paid_at: string | null;
  fulfilled_at: string | null;
}

/**
 * The buyer's handle on their purchase — `THEYE-ORD-4KQ7T2NX`.
 *
 * Prefixed and shaped unlike a license key on purpose: somebody who has both
 * in front of them, one to quote in an e-mail and one to type into the signup
 * form, should not be able to confuse them.
 */
export function orderReference(): string {
  const alphabet = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
  const body = Array.from(
    crypto.randomBytes(8),
    (b) => alphabet[b % alphabet.length],
  ).join("");
  return `THEYE-ORD-${body}`;
}

/**
 * How many keys one e-mail may be given in a day, and how many the portal will
 * hand out in total while it is not charging for them.
 *
 * The second cap only bites when payments are skipped, and it is the one that
 * matters: a key costs nothing to issue but redeeming it provisions a Neon
 * project, so an unattended free-key endpoint is an unattended bill. Both are
 * env-tunable because the right numbers are a business decision, not a
 * property of the code.
 */
const PER_EMAIL_PER_DAY = Number(process.env.ORDERS_PER_EMAIL_PER_DAY ?? 3);
const FREE_KEYS_PER_DAY = Number(process.env.FREE_KEYS_PER_DAY ?? 25);

async function assertWithinLimits(email: string): Promise<void> {
  const sql = controlDb();

  const mine = (await sql`
    SELECT count(*)::int AS n FROM orders
    WHERE lower(email) = ${email.toLowerCase()}
      AND created_at > now() - interval '1 day'
  `) as { n: number }[];
  if ((mine[0]?.n ?? 0) >= PER_EMAIL_PER_DAY) {
    throw new OrderError(
      "That e-mail has already been issued today's licenses. Write to " +
        "support@7void.uk if you need another.",
      429,
    );
  }

  if (!paymentsSkipped()) return;

  const free = (await sql`
    SELECT count(*)::int AS n FROM orders
    WHERE provider = 'none'
      AND created_at > now() - interval '1 day'
  `) as { n: number }[];
  if ((free[0]?.n ?? 0) >= FREE_KEYS_PER_DAY) {
    throw new OrderError(
      "The portal has issued as many licenses as it can today. Please try " +
        "tomorrow, or write to support@7void.uk.",
      429,
    );
  }
}

export interface CheckoutInput {
  product: string;
  companyName: string;
  email: string;
  /** Where a hosted gateway should return the buyer to. */
  callbackUrl: string;
}

export interface CheckoutResult {
  reference: string;
  status: "fulfilled" | "redirect";
  /** Present once the order is settled and the key has been cut. */
  licenseKey?: string;
  /** Present when the buyer must go and approve the payment first. */
  redirectUrl?: string;
  amount: number;
  currency: string;
  paid: boolean;
}

/**
 * Take an order, settle it, and hand back a license key.
 *
 * Written as one function because the three steps are not independently
 * useful: an order nobody paid for is litter, and a payment with no key issued
 * is money taken for nothing. Anything that fails after the row exists leaves
 * the row behind with its real status, so a buyer who was charged and got
 * nothing can be found by looking for `status = 'paid'` with a null key.
 */
export async function checkout(input: CheckoutInput): Promise<CheckoutResult> {
  const product = input.product.trim();
  if (!PRODUCTS.includes(product as Product)) {
    throw new OrderError("Choose which system you are buying.");
  }
  const companyName = input.companyName.trim();
  if (companyName.length < 2 || companyName.length > 120) {
    throw new OrderError("Enter your company name.");
  }
  const email = input.email.trim();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
    throw new OrderError("Enter a valid e-mail address.");
  }

  await ensureOrders();
  await assertWithinLimits(email);

  const sql = controlDb();
  const reference = orderReference();
  const { amount, currency } = licensePrice();
  const provider = activeProvider();

  await sql`
    INSERT INTO orders (reference, product, company_name, email, amount,
                        currency, provider, status)
    VALUES (${reference}, ${product}, ${companyName}, ${email}, ${amount},
            ${currency}, ${provider}, 'pending')
  `;

  let outcome: PaymentOutcome;
  try {
    outcome = await requestPayment({
      reference,
      amount,
      currency,
      email,
      description: `THEYE ${product} license`,
      callbackUrl: input.callbackUrl,
    });
  } catch (e) {
    await sql`UPDATE orders SET status = 'failed' WHERE reference = ${reference}`;
    if (e instanceof PaymentNotConfigured) {
      // The operator's problem, not the buyer's, so it is logged in full and
      // reported in general terms.
      console.error("payment provider misconfigured", e);
      throw new OrderError(
        "Online purchase is not available just now. Please write to " +
          "support@7void.uk.",
        503,
      );
    }
    throw e;
  }

  if (outcome.status === "failed") {
    await sql`
      UPDATE orders SET status = 'failed', provider_ref = ''
      WHERE reference = ${reference}
    `;
    throw new OrderError(outcome.reason, 402);
  }

  if (outcome.status === "redirect") {
    await sql`
      UPDATE orders SET provider_ref = ${outcome.providerRef}
      WHERE reference = ${reference}
    `;
    return {
      reference,
      status: "redirect",
      redirectUrl: outcome.url,
      amount,
      currency,
      paid: false,
    };
  }

  await sql`
    UPDATE orders
    SET status = 'paid', provider_ref = ${outcome.providerRef}, paid_at = now()
    WHERE reference = ${reference}
  `;

  const licenseKey = await fulfil(reference);
  return {
    reference,
    status: "fulfilled",
    licenseKey,
    amount,
    currency,
    paid: !paymentsSkipped(),
  };
}

/**
 * Cut the key for an order that has been paid, and remember which order it
 * came from.
 *
 * Idempotent: a gateway that delivers the same confirmation twice — which they
 * all do eventually — gets back the key it was already given rather than a
 * second one. Without that, one payment can end up buying two systems.
 */
export async function fulfil(reference: string): Promise<string> {
  const sql = controlDb();
  const rows = (await sql`
    SELECT reference, product, email, company_name, status, license_key
    FROM orders WHERE reference = ${reference} LIMIT 1
  `) as Record<string, unknown>[];
  const order = rows[0];
  if (!order) throw new OrderError("No such order.", 404);

  if (order.license_key) return String(order.license_key);
  if (order.status !== "paid") {
    throw new OrderError("That order has not been paid.", 409);
  }

  const key = generateLicenseKey();
  // No expiry: a one-time purchase does not lapse. `signup` copies this null
  // onto the company as `subscription_until`, which `companyRefusal` reads as
  // "serve them", so the company keeps its cloud for good.
  await sql`
    INSERT INTO license_keys (key, product, issued_to, expires_at)
    VALUES (${key}, ${String(order.product)}, ${String(order.email)}, NULL)
  `;
  await sql`
    UPDATE orders
    SET license_key = ${key}, status = 'fulfilled', fulfilled_at = now()
    WHERE reference = ${reference}
  `;
  await audit(
    String(order.email),
    "self_serve_license",
    `${String(order.product)} -> ${String(order.company_name)} (${reference})`,
  );
  return key;
}

/** One order, for the buyer looking their purchase up again. */
export async function orderByReference(
  reference: string,
): Promise<Order | null> {
  await ensureOrders();
  const rows = (await controlDb()`
    SELECT id, reference, product, company_name, email, amount, currency,
           provider, provider_ref, status, license_key, created_at, paid_at,
           fulfilled_at
    FROM orders WHERE reference = ${reference} LIMIT 1
  `) as unknown as Order[];
  return rows[0] ?? null;
}
