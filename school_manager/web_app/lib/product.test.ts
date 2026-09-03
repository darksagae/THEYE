import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";

import { visibleSections } from "@theye/web-core/nav";

import { NAV, PRODUCT, formatMoney, formatCount, formatWhen, formatDay } from "./product.ts";

const appDir = fileURLToPath(new URL("../app", import.meta.url));

describe("the sidebar mirrors the office", () => {
  const labels = NAV.flatMap((s) => s.items.map((i) => i.label));

  test("the school has no gate of its own — only the portal's", () => {
    // A bursar and a class teacher use the same app, so unlike the pharmacy
    // nothing here is `managerOnly`. What a teacher cannot see, the portal
    // refuses: the books, the expenses, the audit log and the arrears.
    assert.deepEqual(
      NAV.flatMap((s) => s.items).filter((i) => i.managerOnly),
      [],
    );
  });

  test("a teacher is not offered the money", () => {
    const teacher = ["summary", "students", "marks", "attendance", "timetable", "fees"];
    const shown = visibleSections(NAV, teacher, "teacher").flatMap((s) =>
      s.items.map((i) => i.label),
    );
    assert.ok(!shown.includes("Books"));
    assert.ok(!shown.includes("Arrears"));
    assert.ok(!shown.includes("Audit"));
    assert.ok(shown.includes("Pupils"));
    assert.ok(shown.includes("Fee Desk"));
  });

  test("a bursar sees all of it", () => {
    const bursar = [
      "summary", "students", "marks", "attendance", "timetable",
      "fees", "arrears", "books", "audit",
    ];
    const shown = visibleSections(NAV, bursar, "manager").flatMap((s) =>
      s.items.map((i) => i.label),
    );
    assert.deepEqual(shown, labels);
  });

  test("there is no Staff page, because staff never syncs", () => {
    // `staff` carries usernames and password hashes, and cloud_tables.dart
    // refuses it by name. A tab for it could only ever show nothing.
    assert.ok(!labels.includes("Staff"));
  });

  test("every href has a page behind it", () => {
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
    const served = new Set([
      "summary", "books", "arrears", "branches", "resources",
      "students", "classes", "subjects", "fee-items", "fees", "marks",
      "attendance", "timetable", "expenses", "shifts", "audit", "journal",
    ]);
    for (const item of NAV.flatMap((s) => s.items)) {
      if (item.resource) assert.ok(served.has(item.resource), item.resource);
    }
  });

  test("every table a tab reads is one the sync actually sends", () => {
    // The failure this catches is silent and permanent: a page built against
    // a table that is not in cloud_tables.dart renders empty forever, and
    // nothing anywhere says why.
    const allowlist = readFileSync(
      fileURLToPath(new URL("../../lib/db/cloud_tables.dart", import.meta.url)),
      "utf8",
    );
    const TABLE_FOR: Record<string, string> = {
      students: "students",
      classes: "classes",
      subjects: "subjects",
      "fee-items": "fee_items",
      fees: "fee_payments",
      marks: "marks",
      attendance: "attendance",
      timetable: "timetable",
    };
    for (const item of NAV.flatMap((s) => s.items)) {
      const table = item.resource && TABLE_FOR[item.resource];
      if (!table) continue;
      assert.ok(
        allowlist.includes(`CloudTable('${table}'`),
        `${table} is not in cloud_tables.dart — ${item.label} would be empty forever`,
      );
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
    assert.equal(PRODUCT, "school_manager");
  });

  test("a day has no time on it", () => {
    // A register is kept by the day. "12 March 2026, 00:00" invites somebody
    // to wonder what happened at midnight.
    assert.ok(!formatDay("2026-03-12").includes(":"));
  });
});
