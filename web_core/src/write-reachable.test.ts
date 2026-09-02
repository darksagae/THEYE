import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync, readdirSync } from "node:fs";

/**
 * That the write path can be reached from a page.
 *
 * Three features in this estate have been written, tested and called by
 * nothing: `setSecurityQuestion`, `pullAll` and `GuestSession.start`. Each
 * passed its own unit tests the whole time it was unreachable, because a unit
 * test cannot see that nobody calls the unit. So these read the source.
 */

const WEBS = readdirSync("..", { withFileTypes: true })
  .filter((e) => e.isDirectory() && existsSync(`../${e.name}/web_app/app`))
  .map((e) => e.name)
  .sort();

describe("every web can reach the portal's write half", () => {
  test("there are twelve of them, so a missed one is a failure", () => {
    assert.equal(WEBS.length, 12, WEBS.join(", "));
  });

  for (const web of WEBS) {
    test(`${web} mounts all three handlers`, () => {
      for (const [route, fn] of [
        ["command", "commandRoute"],
        ["outbox", "outboxRoute"],
        ["machines", "machinesRoute"],
      ]) {
        const path = `../${web}/web_app/app/api/control/${route}/route.ts`;
        assert.ok(existsSync(path), `${web} has no /api/control/${route}`);
        assert.match(readFileSync(path, "utf8"), new RegExp(`${fn}\\(\\)`));
      }
    });
  }
});

describe("the form is offered where the table exists, and only there", () => {
  /**
   * Five products — the three schools, the produce yard and the social
   * manager — have no `expenses` table in their local schema at all. Offering
   * the form there would queue an instruction the till can never carry out,
   * and a failed handler is deliberately never acknowledged, so it would come
   * back on every sync for ever.
   */
  const WITHOUT = [
    "campus_manager",
    "produce_system",
    "school_manager",
    "secondary_manager",
    "social_manager",
  ];

  for (const web of WEBS) {
    const page = `../${web}/web_app/app/expenses/page.tsx`;
    if (WITHOUT.includes(web)) {
      test(`${web} offers no expense form, because it keeps no expenses`, () => {
        assert.ok(!existsSync(page), `${web} has an expenses page after all`);
      });
    } else {
      test(`${web} offers the form on its expenses page`, () => {
        assert.ok(existsSync(page), `${web} has no expenses page`);
        const src = readFileSync(page, "utf8");
        assert.match(src, /<RecordExpense role=\{who\.role\} money=\{MONEY\}/);
        // The role has to reach it, or the manager gate inside is decided by
        // a value that is never passed and everybody is a dispenser.
        assert.match(src, /\{\(rows, who\) =>/);
      });
    }
  }
});

describe("the form posts what the portal's catalogue accepts", () => {
  const form = readFileSync("src/components/record-expense.tsx", "utf8");
  const specs = readFileSync("../access_portal/lib/commands.ts", "utf8");

  test("it names a command the portal knows", () => {
    assert.match(form, /command: "record_expense"/);
    assert.match(specs, /record_expense: \{/);
  });

  test("it sends every field the catalogue reads, and no operator", () => {
    for (const field of ["description", "category", "amount", "machine"]) {
      assert.match(form, new RegExp(`\\b${field},`), `never sends ${field}`);
    }
    // The operator and the time are taken from the token and the server clock.
    // A form that sent them would be a form somebody could edit to record
    // spending as a colleague, or into a month that is closed.
    assert.ok(!/operator:/.test(form), "the form must not name the operator");
  });

  test("it reads the outbox, so a queued entry is visible rather than absent", () => {
    assert.match(form, /\/api\/control\/outbox/);
  });
});

describe("what crosses the server/client boundary", () => {
  const form = readFileSync("src/components/record-expense.tsx", "utf8");

  test("the form is a client component", () => {
    assert.match(form, /^"use client";/);
  });

  test("it takes the currency as data, never a formatter", () => {
    // Props reach a client component as JSON. Handing this one the product's
    // `formatMoney` function threw at render — which `next build` passed
    // clean, and a person opening the page met as a bare "Application error:
    // a server-side exception has occurred".
    assert.match(form, /money\?: \{ locale: string; currency: string \}/);
    assert.ok(
      !/formatMoney\?: \(/.test(form),
      "a function prop cannot cross into a client component",
    );
  });

  test("no expenses page hands it a function", () => {
    for (const web of WEBS) {
      const page = `../${web}/web_app/app/expenses/page.tsx`;
      if (!existsSync(page)) continue;
      assert.ok(
        !/<RecordExpense[^>]*formatMoney=/.test(readFileSync(page, "utf8")),
        `${web} passes a function across the boundary`,
      );
    }
  });
});
