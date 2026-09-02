import { test, describe } from "node:test";
import assert from "node:assert/strict";

import { arrears, overview, tolerant, isMissingTable } from "./reports.ts";

/**
 * A fake `sql` tagged-template-and-function, standing in for Neon.
 *
 * `reports.ts` only ever calls it as `sql(text, params)`, which is the shape
 * these tests drive. Queries are matched on a substring rather than in full so
 * a reformatted line does not fail an unrelated assertion.
 */
function fakeSql(
  answers: { match: string; rows?: unknown[]; missing?: boolean }[],
) {
  const seen: { text: string; params: unknown[] }[] = [];
  const sql = (async (text: string, params: unknown[] = []) => {
    seen.push({ text, params });
    for (const a of answers) {
      if (text.includes(a.match)) {
        if (a.missing) {
          const e = new Error(
            `relation "${a.match}" does not exist`,
          ) as Error & { code?: string };
          e.code = "42P01";
          throw e;
        }
        return a.rows ?? [];
      }
    }
    return [];
  }) as never;
  return { sql, seen };
}

/** Every table a till has and a school does not, and vice versa. */
const TILL = [
  { match: "journal_lines", rows: [{ today: 12000, week: 70000 }] },
  { match: "FROM loans", rows: [{ outstanding: 4500 }] },
  { match: "FROM products", rows: [{ n: 7 }] },
  { match: "FROM expenses", rows: [{ m: 30000 }] },
  { match: "FROM shifts", rows: [{ n: 2 }] },
  { match: "FROM students", missing: true },
];

const SCHOOL = [
  { match: "journal_lines", rows: [{ today: 500000, week: 900000 }] },
  { match: "FROM loans", missing: true },
  { match: "FROM products", missing: true },
  { match: "FROM expenses", rows: [{ m: 120000 }] },
  { match: "FROM shifts", rows: [{ n: 1 }] },
  { match: "FROM students", rows: [{ n: 412 }] },
];

describe("the summary is shaped like the product", () => {
  test("a till reports its loans and its low stock", async () => {
    const { sql } = fakeSql(TILL);
    const out = await overview(sql);
    assert.equal(out.loansOutstanding, 4500);
    assert.equal(out.lowStock, 7);
    assert.equal(out.salesToday, 12000);
  });

  test("a school reports neither, and not as zero", async () => {
    // The failure this exists for: `tolerant` returned 0 for a missing table,
    // so a head teacher's dashboard rendered "Loans outstanding: 0" and "Low
    // stock: 0". Nothing about that looks wrong, which is what makes it worse
    // than an error.
    const { sql } = fakeSql(SCHOOL);
    const out = await overview(sql);
    assert.ok(!("loansOutstanding" in out), "loans must be absent, not zero");
    assert.ok(!("lowStock" in out), "low stock must be absent, not zero");
    assert.equal(out.pupilsOnRoll, 412);
  });

  test("a till is not told how many pupils it has", async () => {
    const { sql } = fakeSql(TILL);
    assert.ok(!("pupilsOnRoll" in (await overview(sql))));
  });

  test("an empty table still reads zero, because zero is the answer", async () => {
    // A pharmacy with nothing lent out genuinely has no loans outstanding.
    // Absence must mean "no such concept", never "none today".
    const { sql } = fakeSql([
      ...TILL.filter((a) => a.match !== "FROM loans"),
      { match: "FROM loans", rows: [{ outstanding: 0 }] },
    ]);
    const out = await overview(sql);
    assert.equal(out.loansOutstanding, 0);
  });

  test("takings and expenses are always there, because every product posts them", async () => {
    for (const answers of [TILL, SCHOOL]) {
      const { sql } = fakeSql(answers);
      const out = await overview(sql);
      assert.ok("salesToday" in out);
      assert.ok("salesWeek" in out);
      assert.ok("expensesMonth" in out);
    }
  });

  test("a product with nothing behind it is told nothing, not nought", async () => {
    // produce_system's allowlist is audit_log, trucks and bag_weights: no
    // journal, no accounts, no expenses. Left mandatory, takings would have
    // read nought every day of its life for a product that takes no money at
    // the machine at all.
    const { sql } = fakeSql([
      { match: "journal_lines", missing: true },
      { match: "FROM loans", missing: true },
      { match: "FROM products", missing: true },
      { match: "FROM expenses", missing: true },
      { match: "FROM shifts", missing: true },
      { match: "FROM students", missing: true },
      { match: "FROM trucks", missing: true },
    ]);
    assert.deepEqual(await overview(sql), {});
  });

  test("a yard gets the yard's figures and nobody else's", async () => {
    // Its control app asked for trucksToday, openTrucks and two weights that
    // overview() had never returned — six tiles of nought shown to somebody
    // standing next to a weighbridge.
    const { sql } = fakeSql([
      { match: "journal_lines", missing: true },
      { match: "FROM loans", missing: true },
      { match: "FROM products", missing: true },
      { match: "FROM expenses", missing: true },
      { match: "FROM shifts", missing: true },
      { match: "FROM students", missing: true },
      {
        match: "FROM trucks",
        rows: [{ today: 3, open: 1, kg_in: 4820.5, kg_out: 2100 }],
      },
    ]);
    const out = await overview(sql);
    assert.equal(out.trucksToday, 3);
    assert.equal(out.openTrucks, 1);
    assert.equal(out.kgOffloadedToday, 4820.5);
    assert.equal(out.kgOnloadedToday, 2100);
    assert.ok(!("salesToday" in out), "a yard takes no money at the machine");
  });

  test("a till is not told about trucks", async () => {
    const { sql } = fakeSql([...TILL, { match: "FROM trucks", missing: true }]);
    assert.ok(!("trucksToday" in (await overview(sql))));
  });

  test("the yard's bag weights are joined on branch", async () => {
    // Without it a two-yard company weighs every truck against both yards'
    // bags — the same defect books() and arrears() each had to fix.
    const { sql, seen } = fakeSql([
      { match: "FROM trucks", rows: [{ today: 0, open: 0, kg_in: 0, kg_out: 0 }] },
    ]);
    await overview(sql);
    const q = seen.find((x) => x.text.includes("FROM trucks"))!.text;
    assert.ok(q.includes("w.branch = t.branch"), "joined without branch");
  });

  test("a branch filter is bound, never interpolated", async () => {
    const { sql, seen } = fakeSql(TILL);
    await overview(sql, "campus-b'; DROP TABLE students; --");
    for (const q of seen) {
      assert.ok(!q.text.includes("DROP TABLE"), q.text);
      if (q.text.includes("$1")) {
        assert.equal(q.params[0], "campus-b'; DROP TABLE students; --");
      }
    }
  });
});

describe("arrears", () => {
  const PUPILS = [
    {
      match: "FROM students s",
      rows: [
        {
          id: 1, admission_no: "A1", name: "Aisha", class_name: "P.4",
          charged: 400000, paid: 150000, owed: 250000,
        },
        {
          id: 2, admission_no: "A2", name: "Brian", class_name: "P.4",
          charged: 400000, paid: 400000, owed: 0,
        },
        // Paid a term ahead. GREATEST() in the query floors this at 0.
        {
          id: 3, admission_no: "A3", name: "Cynthia", class_name: "P.5",
          charged: 400000, paid: 900000, owed: 0,
        },
      ],
    },
  ];

  test("one parent paying ahead does not cancel another's debt", async () => {
    // Without the floor Cynthia's -500,000 would net against Aisha's 250,000
    // and tell the bursar the school is owed nothing. The same floor was
    // missing from membership's Renewals.
    const { sql } = fakeSql(PUPILS);
    const out = await arrears(sql);
    assert.equal(out.totalOwed, 250000);
    assert.equal(out.owing, 1);
  });

  test("the query floors each pupil rather than the total", async () => {
    const { sql, seen } = fakeSql(PUPILS);
    await arrears(sql);
    const q = seen[0].text;
    assert.ok(q.includes("GREATEST("), "no per-pupil floor in the SQL");
  });

  test("every join carries branch", async () => {
    // CloudSync keys mirrored tables on (branch, id). Joining on id alone
    // matched each pupil against every campus's copy of their fee schedule and
    // doubled what they owed — silently, and only for multi-branch schools.
    const { sql, seen } = fakeSql(PUPILS);
    await arrears(sql);
    const q = seen[0].text;
    for (const join of [
      "c.branch = s.branch",
      "f.branch = s.branch",
      "pd.branch = s.branch",
    ]) {
      assert.ok(q.includes(join), `join missing ${join}`);
    }
    // And the sub-selects must group by branch too, or the sum they hand back
    // is already both campuses added together before the join can separate it.
    assert.ok(q.includes("GROUP BY branch, class_id"));
    assert.ok(q.includes("GROUP BY branch, student_id"));
  });

  test("a school that has never synced reads as empty, not as an error", async () => {
    const { sql } = fakeSql([{ match: "FROM students s", missing: true }]);
    const out = await arrears(sql);
    assert.deepEqual(out.pupils, []);
    assert.equal(out.totalOwed, 0);
  });
});

describe("what counts as a table that isn't there yet", () => {
  test("Postgres' code and its message are both recognised", () => {
    const withCode = Object.assign(new Error("nope"), { code: "42P01" });
    assert.ok(isMissingTable(withCode));
    assert.ok(isMissingTable(new Error('relation "loans" does not exist')));
  });

  test("any other failure is not swallowed", async () => {
    // A connection refused must not read as an empty dashboard.
    assert.ok(!isMissingTable(new Error("connection refused")));
    await assert.rejects(
      tolerant(async () => {
        throw new Error("connection refused");
      }, "fallback"),
    );
  });
});
