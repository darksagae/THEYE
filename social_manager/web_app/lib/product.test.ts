import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";

import { visibleSections } from "@theye/web-core/nav";

import * as product from "./product.ts";
import { NAV, PRODUCT, formatCount, formatWhen } from "./product.ts";

const root = fileURLToPath(new URL("..", import.meta.url));
const appDir = `${root}app`;

describe("the sidebar", () => {
  test("every href has a page behind it", () => {
    // A nav item pointing at a route that does not exist is a 404 that only
    // shows up when somebody clicks it.
    const routes = new Set(
      readdirSync(appDir, { withFileTypes: true })
        .filter((d) => d.isDirectory() && d.name !== "api")
        .map((d) => `/${d.name}`),
    );
    routes.add("/");
    for (const item of NAV.flatMap((s) => s.items)) {
      assert.ok(routes.has(item.href), `no page for ${item.href}`);
    }
  });

  test("every table a tab reads is one the sync actually sends", () => {
    // The failure this catches is silent and permanent: a page built against a
    // table that is not in cloud_tables.dart renders empty forever, and
    // nothing anywhere says why.
    const allowlist = readFileSync(`${root}../lib/db/cloud_tables.dart`, "utf8");
    const core = /coreTables/.test(allowlist);
    const CORE = new Set([
      "summary", "books", "journal", "expenses", "audit", "shifts", "drawer",
      "branches", "resources",
    ]);
    const TABLE_FOR: Record<string, string> = {
      sales: "sales", "sale-items": "sale_items", "sale-payments": "sale_payments",
      inventory: "products", loans: "loans", "loan-payments": "loan_payments",
      "stock-moves": "stock_moves", "purchase-orders": "purchase_orders",
      returns: "returns",
      students: "students", classes: "classes", subjects: "subjects",
      "fee-items": "fee_items", fees: "fee_payments", marks: "marks",
      attendance: "attendance", timetable: "timetable",
      properties: "properties", units: "units", tenants: "tenants",
      leases: "leases", rent: "rent_payments", charges: "rent_charges",
      maintenance: "maintenance_tickets",
      members: "members", plans: "plans", subscriptions: "subscriptions",
      payments: "payments", "check-ins": "check_ins", holds: "member_holds",
      orders: "orders", menu: "menu_items", "dining-tables": "tables_",
      "order-items": "order_items", "order-payments": "order_payments",
      posts: "posts", schedule: "targets", media: "media", metrics: "metrics",
      trucks: "trucks", "bag-weights": "bag_weights",
      enrolments: "enrolments", programmes: "programmes", courses: "courses",
      teachers: "teachers", terms: "terms",
    };
    for (const item of NAV.flatMap((s) => s.items)) {
      if (!item.resource) continue;
      // A core resource is served by PosCoreSchema, which every product that
      // spreads coreTables has whether or not it names the table.
      if (CORE.has(item.resource) && core) continue;
      const table = TABLE_FOR[item.resource];
      if (!table) continue;
      assert.ok(
        allowlist.includes(`CloudTable('${table}'`),
        `${table} is not in cloud_tables.dart — "${item.label}" would be empty forever`,
      );
    }
  });

  test("a manager-gated tab is a layout decision, never the only guard", () => {
    // What is genuinely off-limits is on the portal's short universal list.
    // Anything gated only here is gated for tidiness, and must not be
    // something a person could not be trusted with.
    const portalRefuses = new Set(["books", "journal", "expenses", "audit", "arrears"]);
    const gatedHere = NAV.flatMap((s) => s.items).filter((i) => i.managerOnly);
    assert.deepEqual(
      gatedHere.filter((i) => i.resource && portalRefuses.has(i.resource)),
      [],
    );
  });

  test("no role given hides nothing", () => {
    assert.ok(visibleSections(NAV, null).length > 0);
  });
});

describe("no page holds a credential", () => {
  test("nothing in this app reads DATABASE_URL", () => {
    const walk = (dir: string): string[] =>
      readdirSync(dir, { withFileTypes: true }).flatMap((d) =>
        d.isDirectory()
          ? walk(`${dir}/${d.name}`)
          : /\.tsx?$/.test(d.name) && !d.name.endsWith(".test.ts")
            ? [`${dir}/${d.name}`]
            : [],
      );
    for (const file of [...walk(`${root}app`), ...walk(`${root}lib`)]) {
      const text = readFileSync(file, "utf8");
      assert.ok(!text.includes("DATABASE_URL"), `${file} names DATABASE_URL`);
      assert.ok(!text.includes("@neondatabase"), `${file} opens Neon directly`);
    }
  });
});

describe("how numbers read", () => {
  test("this product has no money formatter, because it handles no money", () => {
    // social_manager keeps no journal, no chart of accounts and no till. A
    // formatMoney here would be an invitation to put a currency on a page
    // that has none, and the missing export is what stops that.
    assert.ok(!("formatMoney" in product));
  });

  test("a missing or broken count reads as zero, not NaN", () => {
    assert.equal(formatCount(undefined), "0");
    assert.equal(formatCount("not a number"), "0");
  });

  test("an unparseable timestamp is shown as it came", () => {
    assert.equal(formatWhen("sometime tuesday"), "sometime tuesday");
    assert.equal(formatWhen(null), "");
  });
});

describe("which product this is", () => {
  test("it matches the directory, which is what the portal compares", () => {
    assert.ok(PRODUCT.length > 0);
    assert.ok(root.includes(PRODUCT), `${PRODUCT} is not this directory`);
  });
});
