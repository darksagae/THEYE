import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";

import { visibleSections } from "@theye/web-core/nav";

import { NAV, PRODUCT, formatMoney, formatCount, formatWhen } from "./product.ts";

const appDir = fileURLToPath(new URL("../app", import.meta.url));

describe("the sidebar mirrors the counter", () => {
  const labels = NAV.flatMap((s) => s.items.map((i) => i.label));

  test("a dispenser sees what they see at the counter, and no more", () => {
    // pharma_pos/lib/screens/home_screen.dart:176 gates seven tabs behind
    // Session.isManager. The portal's catalogue is the boundary; this checks
    // the layout agrees with it, because a sidebar and a permission that
    // disagree is how somebody ends up staring at a 403.
    // The counter shows a dispenser four screens: POS Terminal, Sales Ledger,
    // Cash Drawer, Settings. Minus the terminal, which is not on the web, that
    // is exactly this list.
    const dispenser = ["summary", "sales", "drawer", "inventory", "loans", "purchase-orders"];
    const shown = visibleSections(NAV, dispenser, "dispenser").flatMap((s) =>
      s.items.map((i) => i.label),
    );
    assert.deepEqual(shown, [
      "Dashboard",
      "Sales Ledger",
      "Cash Drawer",
      "Settings",
    ]);
  });

  test("a manager sees the whole business", () => {
    const manager = [
      "summary", "sales", "drawer", "books", "expenses", "loans",
      "inventory", "purchase-orders", "audit",
    ];
    const shown = visibleSections(NAV, manager, "manager").flatMap((s) =>
      s.items.map((i) => i.label),
    );
    assert.deepEqual(shown, labels);
  });

  test("the portal is still the boundary, not this list", () => {
    // The pharmacy's own narrowing hides inventory from a dispenser; the
    // portal does not refuse it, because a produce clerk is meant to see the
    // stock list. Anything genuinely off-limits must be on the portal's short
    // universal list, and these are the four that are.
    const portalRefuses = new Set(["books", "expenses", "audit", "arrears"]);
    const managerTabs = NAV.flatMap((s) => s.items).filter((i) => i.managerOnly);
    assert.ok(managerTabs.length > 0);
    const alsoRefused = managerTabs.filter(
      (i) => i.resource && portalRefuses.has(i.resource),
    );
    assert.deepEqual(alsoRefused, [], "these are nav-only gates by design");
  });

  test("the POS terminal is not on the web", () => {
    // Ringing up a sale belongs at the counter that holds the drawer, the
    // printer and the stock it is about to decrement.
    assert.ok(!labels.some((l) => /terminal/i.test(l)));
  });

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

  test("every resource a tab names is one the portal serves", () => {
    // The portal's LISTS map plus its computed reports. A tab naming anything
    // else is hidden forever, because it can never appear in the catalogue.
    const served = new Set([
      "summary", "books", "arrears", "branches", "resources",
      "sales", "sale-items", "sale-payments", "purchase-orders", "returns",
      "inventory", "loans", "expenses", "shifts", "audit", "drawer", "journal",
    ]);
    for (const item of NAV.flatMap((s) => s.items)) {
      if (item.resource) assert.ok(served.has(item.resource), item.resource);
    }
  });
});

describe("no page holds a credential", () => {
  test("nothing in this app reads DATABASE_URL", () => {
    // The whole reason for the back-end-for-frontend shape. If this ever
    // fails, a Vercel project that should hold nothing is holding a key to
    // every company's database.
    const walk = (dir: string): string[] =>
      readdirSync(dir, { withFileTypes: true }).flatMap((d) =>
        d.isDirectory()
          ? walk(`${dir}/${d.name}`)
          : /\.tsx?$/.test(d.name) && !d.name.endsWith(".test.ts")
            ? [`${dir}/${d.name}`]
            : [],
      );
    const root = fileURLToPath(new URL("..", import.meta.url));
    for (const file of [...walk(`${root}/app`), ...walk(`${root}/lib`)]) {
      const text = readFileSync(file, "utf8");
      assert.ok(!text.includes("DATABASE_URL"), `${file} names DATABASE_URL`);
      assert.ok(!text.includes("@neondatabase"), `${file} opens Neon directly`);
    }
  });
});

describe("how numbers read", () => {
  test("money is whole shillings", () => {
    // The till takes no decimals. "UGX 12,000.00" would claim a precision the
    // counter never has.
    assert.ok(!formatMoney(12000).includes("."));
    assert.ok(formatMoney(12000).includes("12,000"));
  });

  test("a missing or broken figure reads as zero, not NaN", () => {
    assert.equal(formatMoney(null), formatMoney(0));
    assert.equal(formatMoney("not a number"), formatMoney(0));
    assert.equal(formatCount(undefined), "0");
  });

  test("an unparseable timestamp is shown as it came", () => {
    // The raw string is at least a fact about the record; "Invalid Date" is
    // not, and it hides which row is the odd one.
    assert.equal(formatWhen("sometime tuesday"), "sometime tuesday");
    assert.equal(formatWhen(null), "");
    assert.ok(formatWhen("2026-03-04T09:15:00Z").length > 0);
  });
});

describe("which product this is", () => {
  test("it matches the directory, which is what the portal compares", () => {
    assert.equal(PRODUCT, "pharma_pos");
  });
});
