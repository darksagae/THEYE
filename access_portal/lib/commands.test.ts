import { test, describe } from "node:test";
import assert from "node:assert/strict";

import {
  CommandRefused,
  SPECS,
  enqueue,
  machineAtSite,
  pending,
} from "./commands.ts";
import type { Claims } from "./auth.ts";

function who(role = "manager"): Claims {
  return {
    sub: "aisha", aid: 1, cid: 7, company: "Acme", slug: "acme",
    db: "theye_acme", role, iat: 0, exp: 0,
  } as Claims;
}

/** Records the SQL it was given and answers from a fixed script. */
function fakeSql(answers: { match: string; rows: unknown[] }[] = []) {
  const seen: { text: string; params: unknown[] }[] = [];
  const sql = (async (text: string, params: unknown[] = []) => {
    seen.push({ text, params });
    for (const a of answers) if (text.includes(a.match)) return a.rows;
    return [{ id: 99 }];
  }) as never;
  return { sql, seen };
}

describe("what a web may ask a counter machine to do", () => {
  test("an expense is queued, with the operator taken from the token", async () => {
    const { sql, seen } = fakeSql();
    const out = await enqueue(
      sql, who(), "record_expense",
      // The body names an operator and a time. Both are ignored.
      { description: "Fuel", amount: "40000", operator: "somebody-else",
        at: "1999-01-01T00:00:00Z" },
      "till-1",
    );
    assert.equal(out.command, "record_expense");
    const payload = JSON.parse(String(seen.at(-1)!.params[3]));
    assert.equal(payload.operator, "aisha", "operator must come from the token");
    assert.notEqual(payload.at, "1999-01-01T00:00:00Z");
    assert.equal(payload.amount, 40000);
    assert.equal(payload.category, "general");
  });

  test("the company id is the token's, never the body's", async () => {
    const { sql, seen } = fakeSql();
    await enqueue(sql, who(), "resync", { company_id: 999, cid: 999 }, null);
    assert.equal(seen.at(-1)!.params[0], 7);
  });

  test("a dispenser cannot post spending they could not read", async () => {
    const { sql } = fakeSql();
    await assert.rejects(
      () => enqueue(sql, who("staff"), "record_expense",
        { description: "Fuel", amount: 1 }, "till-1"),
      (e: CommandRefused) => e.status === 403,
    );
  });

  test("an instruction outside the catalogue is refused by name", async () => {
    // `sync_users` is a real command the portal issues to itself after a
    // password reset. It is absent from SPECS precisely so that nobody can ask
    // for one over HTTP and hand a machine a password hash of their choosing.
    const { sql } = fakeSql();
    assert.ok(!("sync_users" in SPECS));
    await assert.rejects(
      () => enqueue(sql, who(), "sync_users",
        { users: [{ username: "aisha", password_hash: "x" }] }, "till-1"),
      (e: CommandRefused) => e.status === 404,
    );
  });

  test("nothing but resync may go to every machine at once", () => {
    // Six counters each writing their own copy of one expense, and pushing all
    // six, is the failure this flag exists to stop.
    for (const [name, spec] of Object.entries(SPECS)) {
      if (name !== "resync") {
        assert.equal(spec.broadcast, false, `${name} must not broadcast`);
      }
    }
  });

  test("an unaddressed expense is refused, not queued for nobody", async () => {
    const { sql, seen } = fakeSql();
    await assert.rejects(
      () => enqueue(sql, who(), "record_expense",
        { description: "Fuel", amount: 1 }, null),
      (e: CommandRefused) => e.status === 409,
    );
    assert.equal(seen.length, 0, "refused after validation, before the insert");
  });

  test("a full re-send needs no address", async () => {
    const { sql } = fakeSql();
    const out = await enqueue(sql, who(), "resync", {}, null);
    assert.equal(out.machineId, null);
  });
});

describe("the figures a form can carry", () => {
  const bad: [string, unknown][] = [
    ["nothing", ""],
    ["words", "forty thousand"],
    ["zero", 0],
    ["negative", -500],
    ["infinite", Infinity],
    ["absurd", 5e11],
  ];

  test("an empty box is told to enter one, not that nought is too small", async () => {
    // `Number("")` is 0, so the first version answered "The amount must be
    // more than zero" to somebody who had typed nothing at all — and sent them
    // hunting for a figure that was never there.
    const { sql } = fakeSql();
    await assert.rejects(
      () => enqueue(sql, who(), "record_expense",
        { description: "Fuel", amount: "  " }, "till-1"),
      (e: CommandRefused) => e.message === "Enter an amount.",
    );
  });

  test("a refusal about a vowel word reads as English", async () => {
    // "Enter a amount." was what the first version said, on the one screen
    // most likely to be read by somebody already annoyed.
    const { sql } = fakeSql();
    await assert.rejects(
      () => enqueue(sql, who(), "record_expense", {}, "till-1"),
      (e: CommandRefused) => !/\ba amount\b|\ba a[eiou]/.test(e.message),
    );
  });

  test("words are told they are words, not that they are too small", async () => {
    const { sql } = fakeSql();
    await assert.rejects(
      () => enqueue(sql, who(), "record_expense",
        { description: "Fuel", amount: "forty thousand" }, "till-1"),
      (e: CommandRefused) => /not a number/.test(e.message),
    );
  });
  for (const [label, value] of bad) {
    test(`${label} is refused with a sentence`, async () => {
      const { sql } = fakeSql();
      await assert.rejects(
        () => enqueue(sql, who(), "record_expense",
          { description: "Fuel", amount: value }, "till-1"),
        (e: CommandRefused) => {
          assert.ok(e instanceof CommandRefused);
          assert.match(e.message, /[a-z]/, "must be readable, not a code");
          return true;
        },
      );
    });
  }

  test("shillings and cents survive, sub-cents do not", async () => {
    const { sql, seen } = fakeSql();
    await enqueue(sql, who(), "record_expense",
      { description: "Fuel", amount: "1234.567" }, "till-1");
    assert.equal(JSON.parse(String(seen.at(-1)!.params[3])).amount, 1234.57);
  });

  test("a description is required and a category is not", async () => {
    const { sql, seen } = fakeSql();
    await assert.rejects(() => enqueue(sql, who(), "record_expense",
      { description: "   ", amount: 100 }, "till-1"));
    await enqueue(sql, who(), "record_expense",
      { description: "Fuel", amount: 100 }, "till-1");
    assert.equal(JSON.parse(String(seen.at(-1)!.params[3])).category, "general");
  });
});

describe("addressing a site", () => {
  test("the machine last seen at the site wins", async () => {
    const { sql, seen } = fakeSql([
      { match: "FROM machines", rows: [{ machine_id: "till-2" }] },
    ]);
    assert.equal(await machineAtSite(sql, 7, "kabale"), "till-2");
    const q = seen[0].text;
    assert.ok(q.includes("last_seen_at DESC"), "must prefer the live machine");
    assert.ok(q.includes("status = 'active'"), "a revoked machine cannot be sent to");
    assert.deepEqual(seen[0].params, [7, "kabale"]);
  });

  test("a site with no bound machine answers null rather than guessing", async () => {
    const { sql } = fakeSql([{ match: "FROM machines", rows: [] }]);
    assert.equal(await machineAtSite(sql, 7, "kabale"), null);
  });

  test("the site is bound, never interpolated", async () => {
    const { sql, seen } = fakeSql([{ match: "FROM machines", rows: [] }]);
    await machineAtSite(sql, 7, "'; DROP TABLE machines; --");
    assert.ok(!seen[0].text.includes("DROP TABLE"));
  });
});

describe("the outbox", () => {
  test("each waiting instruction reads as a sentence", async () => {
    const { sql } = fakeSql([
      {
        match: "delivered_at IS NULL",
        rows: [
          { id: 1, machine_id: "till-1", command: "record_expense",
            payload: { description: "Fuel", amount: 40000 },
            created_at: "2026-09-02T10:00:00Z" },
          { id: 2, machine_id: null, command: "resync", payload: {},
            created_at: "2026-09-02T10:01:00Z" },
        ],
      },
    ]);
    const out = await pending(sql, 7);
    assert.match(out[0].description, /Fuel/);
    assert.equal(out[0].amount, 40000, "the figure travels beside the words");
    assert.ok(!/40000/.test(out[0].description),
      "the raw number must not be in the sentence — the web formats it");
    assert.match(out[1].description, /Re-send/);
  });

  test("a command the catalogue has since dropped still renders", async () => {
    // It was valid when it was queued and it is still in the queue. Throwing
    // here would take the whole page down over one retired instruction.
    const { sql } = fakeSql([
      {
        match: "delivered_at IS NULL",
        rows: [{ id: 3, machine_id: null, command: "sync_users",
                 payload: null, created_at: "2026-09-02T10:00:00Z" }],
      },
    ]);
    assert.equal((await pending(sql, 7))[0].description, "sync_users");
  });
});

describe("a product that does not keep the thing", () => {
  // Five of the twelve webs — the three schools, the produce yard and the
  // social manager — have no `expenses` table anywhere in their local schema.
  // Queued anyway, the till's handler throws `no such table`, the command is
  // deliberately not acknowledged, and it comes back on every sync for ever.
  const absent = async () => false;
  const present = async () => true;

  test("an expense is refused where there is nothing to write it into", async () => {
    const { sql, seen } = fakeSql();
    await assert.rejects(
      () => enqueue(sql, who(), "record_expense",
        { description: "Fuel", amount: 100 }, "till-1", absent),
      (e: CommandRefused) => {
        assert.equal(e.status, 409);
        assert.match(e.message, /expenses/);
        return true;
      },
    );
    assert.equal(seen.length, 0, "refused before anything is queued");
  });

  test("and queued where there is", async () => {
    const { sql } = fakeSql();
    const out = await enqueue(sql, who(), "record_expense",
      { description: "Fuel", amount: 100 }, "till-1", present);
    assert.equal(out.command, "record_expense");
  });

  test("a command that needs no table is not asked about one", async () => {
    const { sql } = fakeSql();
    let asked = false;
    await enqueue(sql, who(), "resync", {}, null, async () => {
      asked = true;
      return false;
    });
    assert.equal(asked, false, "resync needs no table and must not be gated");
  });

  test("every spec naming a table names one the mirror could hold", () => {
    for (const [name, spec] of Object.entries(SPECS)) {
      if (spec.requires !== undefined) {
        assert.match(spec.requires, /^[a-z_]+$/, `${name} requires a table name`);
      }
    }
  });
});
