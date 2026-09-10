import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

import { orderReference } from "./orders.ts";
import { ORDERS_DDL } from "./schema.ts";
import {
  activeProvider,
  licensePrice,
  paymentsSkipped,
  requestPayment,
} from "./payments.ts";

const read = (rel: string) =>
  readFileSync(fileURLToPath(new URL(rel, import.meta.url)), "utf8");

describe("a buyer can reach a key without us", () => {
  test("the checkout route is not behind a session or the admin secret", () => {
    // The whole point. Every other write route on this portal authenticates;
    // this one cannot, because the person using it has no account yet — that
    // is the thing they are here to be able to create.
    const route = read("../app/api/checkout/route.ts");
    assert.ok(!/adminAuthorized|currentClaims|currentSession/.test(route));
    assert.match(route, /export async function POST/);
  });

  test("the buy page is reachable from the portal's front door", () => {
    // A self-serve flow nobody can find is the manual flow with extra files.
    assert.match(read("../app/page.tsx"), /href="\/buy"/);
    assert.match(read("../app/signup/page.tsx"), /href="\/buy"/);
  });

  test("the key issued travels to signup without being retyped", () => {
    assert.match(read("../app/buy/buy-form.tsx"), /\/signup\?key=/);
    assert.match(read("../app/signup/page.tsx"), /initialKey/);
    assert.match(read("../app/signup/signup-form.tsx"), /defaultValue=\{initialKey\}/);
  });
});

describe("order references", () => {
  test("they cannot be confused with a license key", () => {
    // Both are THEYE-something and a buyer holds both at once. The prefix and
    // the group shape are what stop one being typed into the other's box.
    const ref = orderReference();
    assert.match(ref, /^THEYE-ORD-[0-9A-HJKMNP-TV-Z]{8}$/);
    assert.ok(!/^THEYE-[0-9A-Z]{5}-[0-9A-Z]{5}-[0-9A-Z]{5}$/.test(ref));
  });

  test("they do not repeat", () => {
    const seen = new Set(Array.from({ length: 500 }, orderReference));
    assert.equal(seen.size, 500);
  });
});

describe("the payment provider is a swap, not a rewrite", () => {
  test("with nothing configured, no money is claimed to have moved", () => {
    delete process.env.PAYMENTS_PROVIDER;
    assert.equal(activeProvider(), "none");
    assert.ok(paymentsSkipped());
    // Zero, not "the price we would have charged": an order that took nothing
    // must not record a figure it never collected.
    assert.equal(licensePrice().amount, 0);
  });

  test("the free path still settles, so everything downstream is exercised", async () => {
    delete process.env.PAYMENTS_PROVIDER;
    const outcome = await requestPayment({
      reference: "THEYE-ORD-TEST0000",
      amount: 0,
      currency: "UGX",
      email: "buyer@example.com",
      description: "test",
      callbackUrl: "https://example.test/buy/complete",
    });
    assert.equal(outcome.status, "paid");
    // Recorded as what it is, so a free key can be told from a paid one later.
    assert.equal(
      outcome.status === "paid" ? outcome.providerRef : "",
      "no-payment-configured",
    );
  });

  test("pesapal without credentials refuses rather than pretending", async () => {
    process.env.PAYMENTS_PROVIDER = "pesapal";
    delete process.env.PESAPAL_CONSUMER_KEY;
    delete process.env.PESAPAL_CONSUMER_SECRET;
    await assert.rejects(
      () =>
        requestPayment({
          reference: "THEYE-ORD-TEST0001",
          amount: 100000,
          currency: "UGX",
          email: "buyer@example.com",
          description: "test",
          callbackUrl: "https://example.test/buy/complete",
        }),
      /PESAPAL_CONSUMER_KEY/,
    );
    delete process.env.PAYMENTS_PROVIDER;
  });
});

describe("a one-time purchase does not lapse", () => {
  test("fulfilment issues the key with no expiry", () => {
    // `signup` copies the key's expires_at onto the company as
    // subscription_until, and companyRefusal reads null as "serve them". A
    // date here would quietly turn the one-time sale into a subscription that
    // cuts off.
    const src = read("./orders.ts");
    assert.match(
      src,
      /INSERT INTO license_keys \(key, product, issued_to, expires_at\)\s*\n\s*VALUES \(\$\{key\}, \$\{String\(order\.product\)\}, \$\{String\(order\.email\)\}, NULL\)/,
    );
  });

  test("fulfilment is idempotent, so one payment buys one system", () => {
    const src = read("./orders.ts");
    assert.match(src, /if \(order\.license_key\) return String\(order\.license_key\)/);
  });
});

describe("the flow bootstraps itself on a fresh deploy", () => {
  test("checkout creates its own table rather than needing admin/migrate", () => {
    // /api/admin/migrate is behind ADMIN_SECRET. A buyer cannot run it, and
    // the point of this whole file is that a buyer needs nobody.
    const src = read("./orders.ts");
    assert.match(src, /await ensureOrders\(\);\s*\n\s*await assertWithinLimits/);
    assert.match(src, /applyDdl\(controlDb\(\), CONTROL_DDL\)/);
  });

  test("it applies the whole control plane, not just the order tables", () => {
    // Found by running the chain against a genuinely empty database:
    // orders.license_key references license_keys(key), so creating the order
    // book alone fails with `relation "license_keys" does not exist`. On a
    // control plane somebody had already migrated it worked, which is exactly
    // the kind of bug that waits for the first real deployment.
    const src = read("./orders.ts");
    assert.ok(!/ORDERS_DDL/.test(src), "the orders-only list is not enough");
    assert.match(src, /CONTROL_DDL/);
  });

  test("the order book really does depend on license_keys", () => {
    // If this FK is ever dropped the rule above stops being load-bearing, and
    // whoever drops it should be told so here rather than finding out live.
    const ddl = ORDERS_DDL.join("\n");
    assert.match(ddl, /license_key\s+text REFERENCES license_keys\(key\)/);
  });

  test("a failed bootstrap is not remembered as done", () => {
    // Memoising a rejection would leave buying broken until the serverless
    // instance recycled, for what may have been one bad second.
    assert.match(read("./orders.ts"), /controlReady = null;\s*\n\s*throw e;/);
  });

  test("the orders DDL is idempotent, so re-applying is free", () => {
    for (const statement of ORDERS_DDL) {
      assert.match(statement, /IF NOT EXISTS/);
    }
  });
});

describe("the first screen a new customer sees", () => {
  test("a figure the company has not got renders as nought, not NaN", () => {
    // overview() omits a key entirely when the table behind it does not exist,
    // which is every key on signup day. Math.round(undefined) is NaN, so the
    // dashboard greeted every new customer with "UGX NaN" four times over.
    const src = read("../app/dashboard/page.tsx");
    assert.match(src, /Number\(n \?\? 0\) \|\| 0/);
    assert.ok(
      !/`UGX \$\{Math\.round\(n\)/.test(src),
      "the formatter must not take a bare number it cannot trust",
    );
  });

  test("the all-zero banner survives a missing key too", () => {
    // `undefined === 0` is false, so the banner was one absent table away from
    // never showing on the products it was written for.
    assert.match(
      read("../app/dashboard/page.tsx"),
      /every\(\(v\) => Number\(v \?\? 0\) === 0\)/,
    );
  });
});
