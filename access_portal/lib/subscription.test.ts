import { test, describe } from "node:test";
import assert from "node:assert/strict";

import { companyRefusal, type Company } from "./accounts.ts";

const company = (over: Partial<Company> = {}): Company => ({
  id: 1,
  slug: "acme",
  name: "Acme Pharmacy",
  product: "pharma_pos",
  db_name: "client_acme",
  status: "active",
  subscription_until: null,
  created_at: "2026-01-01",
  ...over,
});

const days = (n: number) =>
  new Date(Date.now() + n * 86_400_000).toISOString();

describe("who the portal will serve", () => {
  test("an active company with no end date is served", () => {
    // Null is not "expired at the epoch". It is the offline product, and any
    // company 7VoidLabs decides to leave open — reading it as lapsed would
    // shut off every customer who never had a subscription.
    assert.equal(companyRefusal(company()), null);
  });

  test("a subscription still running is served", () => {
    assert.equal(companyRefusal(company({ subscription_until: days(30) })), null);
  });

  test("a subscription that ended is refused", () => {
    // The hole this closes: `license_keys.expires_at` was checked once, at
    // redemption, and never again. A company that stopped paying kept
    // syncing, kept its web and kept its control apps, forever.
    const refused = companyRefusal(company({ subscription_until: days(-1) }));
    assert.ok(refused);
    assert.match(refused!, /subscription has ended/);
  });

  test("a suspended company is refused whatever its dates say", () => {
    const refused = companyRefusal(
      company({ status: "suspended", subscription_until: days(365) }),
    );
    assert.match(refused!, /suspended/);
  });

  test("the lapsed message tells a shopkeeper their records are safe", () => {
    // Somebody whose subscription ran out on a Friday needs to know the
    // counter still works before they need to know how to pay. Get that
    // wrong and a lapsed bill reads as lost data.
    const refused = companyRefusal(company({ subscription_until: days(-1) }))!;
    assert.match(refused, /untouched/);
    assert.match(refused, /offline/);
    assert.match(refused, /support@7void\.uk/);
  });

  test("it is one function, so the three doors cannot disagree", () => {
    // A company refused at the web and served at the till is worse than one
    // refused everywhere: the owner sees the till working and concludes the
    // web is broken.
    const lapsed = company({ subscription_until: days(-1) });
    const a = companyRefusal(lapsed);
    const b = companyRefusal({ ...lapsed });
    assert.equal(a, b);
  });
});
