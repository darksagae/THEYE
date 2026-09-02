import type { NeonQueryFunction } from "@neondatabase/serverless";

type Sql = NeonQueryFunction<false, false>;

const n = (v: unknown): number => Number(v ?? 0);

/**
 * A company database is empty until its till first syncs — the tables simply
 * don't exist yet, because each product's CloudSync creates them on first push.
 * That is a normal state, not an error, so a missing relation reads as "no data
 * yet" rather than a 500.
 */
export function isMissingTable(e: unknown): boolean {
  const code = (e as { code?: string })?.code;
  if (code === "42P01") return true;
  return /relation .* does not exist/i.test(String(e));
}

/** Run a query, falling back when the table hasn't been created yet. */
export async function tolerant<T>(
  run: () => Promise<T>,
  fallback: T,
): Promise<T> {
  try {
    return await run();
  } catch (e) {
    if (isMissingTable(e)) return fallback;
    throw e;
  }
}

/**
 * Like [tolerant], but says *absent* rather than *zero*.
 *
 * The distinction is the whole of the summary's correctness. A pharmacy with
 * no loans outstanding today genuinely has zero, and should read zero. A
 * school has no `loans` table at all, and reading zero there tells the head
 * teacher something about a concept their school does not have — which is
 * worse than an error, because nothing about it looks wrong.
 *
 * Driving this off the tables that exist rather than off a product-to-metrics
 * map means a product added later gets the right dashboard without anybody
 * remembering to update a list here.
 */
async function optional<T>(run: () => Promise<T>): Promise<T | null> {
  try {
    return await run();
  } catch (e) {
    if (isMissingTable(e)) return null;
    throw e;
  }
}

/**
 * The live Home overview.
 *
 * Takings come from the **journal**, not from a `sales` table, and that is what
 * makes this one function work for all thirteen products rather than for a
 * pharmacy. `restaurant_manager` has `orders`, `property_manager` has
 * `rent_payments`, the schools have `fee_payments` and `social_manager` takes
 * no money at all — but every product that takes money posts the same balanced
 * entry, crediting `4000`. Asking the ledger asks the one question they all
 * answer, and gives a figure that agrees with the Books screen by construction.
 *
 * Dates are cast to timestamptz so this works whether the sync stored `at` as
 * ISO-8601 text or as a real timestamp column.
 */
export async function overview(sql: Sql, branch?: string | null) {
  // Every predicate below is built the same way: an optional `AND branch = $n`
  // with the value bound, never interpolated. `branch` reaches here from a
  // query string, so it is a value and only ever a value.
  const b = branch ?? null;
  const p = b === null ? [] : [b];
  const and = b === null ? "" : " AND branch = $1";
  const where = b === null ? "" : " WHERE branch = $1";
  // In the journal query the branch belongs to the LINE, and the entry is
  // joined on branch as well — see the note on the join below.
  const lineAnd = b === null ? "" : " AND l.branch = $1";

  // Optional like the rest: produce_system's allowlist is audit_log, trucks
  // and bag_weights — no journal, no accounts, no expenses. Left mandatory,
  // its dashboard would have said "Takings today: nought" every day of its
  // life, for a product that does not take money at the machine at all.
  const takings = await optional(
    async () =>
      (
        await sql(
          `SELECT
             COALESCE(SUM(l.credit) FILTER (
               WHERE e.at::timestamptz::date = CURRENT_DATE), 0) AS today,
             COALESCE(SUM(l.credit) FILTER (
               WHERE e.at::timestamptz >= date_trunc('week', now())), 0) AS week
           FROM journal_lines l
           JOIN journal_entries e
             ON e.id = l.entry_id AND e.branch = l.branch
           WHERE l.account_code = '4000'${lineAnd}`,
          p,
        )
      )[0] as { today: number; week: number },
  );

  const loans = await optional(
    async () =>
      (
        await sql(
          `SELECT COALESCE(SUM(balance), 0) AS outstanding
             FROM loans WHERE status = 'open'${and}`,
          p,
        )
      )[0] as { outstanding: number },
  );

  const low = await optional(
    async () =>
      (
        await sql(
          `SELECT COUNT(*) AS n FROM products
            WHERE active = 1 AND stock_count <= low_stock_threshold${and}`,
          p,
        )
      )[0] as { n: number },
  );

  const exp = await optional(
    async () =>
      (
        await sql(
          `SELECT COALESCE(SUM(amount), 0) AS m FROM expenses
            WHERE at::timestamptz >= date_trunc('month', now())${and}`,
          p,
        )
      )[0] as { m: number },
  );

  const shift = await optional(
    async () =>
      (
        await sql(
          `SELECT COUNT(*) AS n FROM shifts WHERE logout_at IS NULL${and}`,
          p,
        )
      )[0] as { n: number },
  );

  // What a school is actually asked at the gate: how many children are on the
  // roll. A till has no answer and does not offer one.
  const roll = await optional(
    async () =>
      (
        await sql(`SELECT COUNT(*) AS n FROM students WHERE active = 1${and}`, p)
      )[0] as { n: number },
  );

  // The yard's own figures. produce_system has no journal, no products and no
  // shifts, so every metric above is absent for it — and its control app was
  // asking for trucksToday, kgOffloadedToday and four more that this function
  // has never returned, showing six tiles of nought to somebody standing next
  // to a weighbridge.
  const yard = await optional(
    async () =>
      (
        await sql(
          `SELECT
             COUNT(*) FILTER (
               WHERE t.started_at::timestamptz::date = CURRENT_DATE) AS today,
             COUNT(*) FILTER (WHERE t.status = 'open')                AS open,
             COALESCE(SUM(w.kg) FILTER (
               WHERE t.kind = 'offloading'
                 AND t.started_at::timestamptz::date = CURRENT_DATE), 0) AS kg_in,
             COALESCE(SUM(w.kg) FILTER (
               WHERE t.kind = 'onloading'
                 AND t.started_at::timestamptz::date = CURRENT_DATE), 0) AS kg_out
           FROM trucks t
           -- The join carries branch because CloudSync keys mirrored rows on
           -- (branch, id): without it a two-yard company weighs every truck
           -- against both yards' bags.
           LEFT JOIN bag_weights w
             ON w.truck_id = t.id AND w.branch = t.branch
          WHERE TRUE${b === null ? "" : " AND t.branch = $1"}`,
          p,
        )
      )[0] as { today: number; open: number; kg_in: number; kg_out: number },
  );

  // Built by assignment rather than as one object literal so a metric whose
  // table is absent is *missing from the response*, not present and zero. The
  // dashboards render whatever keys arrive, so a school's page has no low
  // stock tile at all rather than one reading nought.
  const out: Record<string, number> = {};
  if (takings) {
    out.salesToday = n(takings.today);
    out.salesWeek = n(takings.week);
  }
  if (exp) out.expensesMonth = n(exp.m);
  if (loans) out.loansOutstanding = n(loans.outstanding);
  if (low) out.lowStock = n(low.n);
  if (shift) out.onShift = n(shift.n);
  if (roll) out.pupilsOnRoll = n(roll.n);
  if (yard) {
    out.trucksToday = n(yard.today);
    out.openTrucks = n(yard.open);
    out.kgOffloadedToday = n(yard.kg_in);
    out.kgOnloadedToday = n(yard.kg_out);
  }
  return out;
}

/**
 * The branches (or sites) that have synced, for the picker in a control app.
 *
 * Empty before the first push: `branches` is created by CloudSync, like every
 * other table here.
 */
export async function branches(
  sql: Sql,
): Promise<{ id: string; name: string }[]> {
  return tolerant(
    async () =>
      (
        (await sql(
          `SELECT branch_id, name FROM branches ORDER BY name`,
        )) as { branch_id: string; name: string | null }[]
      ).map((r) => ({ id: r.branch_id, name: r.name || r.branch_id })),
    [] as { id: string; name: string }[],
  );
}

const DEBIT_NORMAL = new Set(["asset", "expense"]);

/**
 * The books, computed from the double-entry journal the till posts: P&L, VAT
 * owed, debtors, cash, and the full trial balance. Mirrors the main app's
 * Ledger reports so the numbers match the counter exactly.
 */
export async function books(sql: Sql, branch?: string | null) {
  // DISTINCT on accounts is load-bearing, not tidiness. CloudSync writes the
  // chart of accounts with PRIMARY KEY (branch, code), so a client with two
  // branches holds two rows per account code. Joining that straight to
  // journal_lines - which is not filtered by branch - matched every line
  // against every branch's copy of its account, and the GROUP BY then folded
  // the doubled sums back into one row that looked perfectly ordinary. Revenue,
  // VAT owed, receivables and the whole trial balance came out multiplied by
  // the number of branches. Single-branch clients were unaffected, which is
  // why it survived this long.
  // The branch predicate belongs in the JOIN rather than a WHERE: on a LEFT
  // JOIN, moving it out would turn an account with no lines in this branch
  // into a row that disappears instead of one that reads zero, and a trial
  // balance with accounts missing is worse than one with empty ones.
  const b = branch ?? null;
  const p = b === null ? [] : [b];
  const branchJoin = b === null ? "" : " AND l.branch = $1";
  const rows = await tolerant(
    async () =>
      (await sql(
        `SELECT a.code, a.name, a.kind,
                COALESCE(SUM(l.debit), 0)  AS debit,
                COALESCE(SUM(l.credit), 0) AS credit
         FROM (SELECT DISTINCT code, name, kind FROM accounts) a
         LEFT JOIN journal_lines l
           ON l.account_code = a.code${branchJoin}
         GROUP BY a.code, a.name, a.kind
         ORDER BY a.code`,
        p,
      )) as {
        code: string;
        name: string;
        kind: string;
        debit: number;
        credit: number;
      }[],
    [] as {
      code: string;
      name: string;
      kind: string;
      debit: number;
      credit: number;
    }[],
  );

  const trialBalance = rows.map((r) => {
    const debit = n(r.debit);
    const credit = n(r.credit);
    const balance = DEBIT_NORMAL.has(r.kind) ? debit - credit : credit - debit;
    return { code: r.code, name: r.name, kind: r.kind, debit, credit, balance };
  });

  const bal = (code: string) =>
    trialBalance.find((r) => r.code === code)?.balance ?? 0;

  return {
    revenue: bal("4000"),
    costOfSales: bal("5000"),
    expenses: bal("6000"),
    vatCollected: bal("2000"),
    receivables: bal("1100"),
    cash: bal("1000") + bal("1010"), // cash on hand + mobile money
    trialBalance,
  };
}

/**
 * Who owes the school money.
 *
 * The one question a bursar actually asks, and the one the flat record lists
 * cannot answer: what a pupil owes is the fees charged to their *class* minus
 * what they have paid, which is a join across three tables. Answering it in
 * the browser would mean shipping every pupil and every payment to it.
 *
 * The sum is deliberately the same one `SchoolDatabase.feesDueFor` computes —
 * every `fee_items` row for the class, with no term filter — so the web agrees
 * with the counter. If that is the wrong definition it is wrong in both
 * places, which is the only kind of wrong worth having here.
 *
 * **Every join carries `branch`.** CloudSync gives each mirrored table a
 * composite primary key of `(branch, id)`, so a school that syncs from two
 * campuses holds two rows per class and two per fee item. Joining on `id`
 * alone matched each pupil against every campus's copy of their fee schedule
 * and doubled what they owed — silently, and only for multi-branch schools.
 * That is the same defect `books()` documents at its `DISTINCT`.
 */
export async function arrears(sql: Sql, branch?: string | null) {
  const b = branch ?? null;
  const p = b === null ? [] : [b];
  const and = b === null ? "" : " AND s.branch = $1";

  const rows = await tolerant(
    async () =>
      (await sql(
        `SELECT s.id,
                s.admission_no,
                s.name,
                COALESCE(c.name, '') AS class_name,
                COALESCE(f.charged, 0) AS charged,
                COALESCE(pd.paid, 0)   AS paid,
                GREATEST(COALESCE(f.charged, 0) - COALESCE(pd.paid, 0), 0) AS owed
           FROM students s
           LEFT JOIN classes c
             ON c.id = s.class_id AND c.branch = s.branch
           LEFT JOIN (SELECT branch, class_id, SUM(amount) AS charged
                        FROM fee_items GROUP BY branch, class_id) f
             ON f.class_id = s.class_id AND f.branch = s.branch
           LEFT JOIN (SELECT branch, student_id, SUM(amount) AS paid
                        FROM fee_payments GROUP BY branch, student_id) pd
             ON pd.student_id = s.id AND pd.branch = s.branch
          WHERE s.active = 1${and}
          ORDER BY owed DESC, s.name`,
        p,
      )) as {
        id: number;
        admission_no: string;
        name: string;
        class_name: string;
        charged: number;
        paid: number;
        owed: number;
      }[],
    [] as never[],
  );

  const pupils = rows.map((r) => ({
    id: Number(r.id),
    admissionNo: String(r.admission_no),
    name: String(r.name),
    className: String(r.class_name),
    charged: n(r.charged),
    paid: n(r.paid),
    owed: n(r.owed),
  }));

  return {
    pupils,
    // GREATEST(..., 0) in the query is what makes this a sum of debts rather
    // than a net position. One parent who paid a term ahead must not cancel
    // out another parent's arrears and tell the bursar the school is owed less
    // than it is. The same floor was missing from membership's Renewals.
    totalOwed: pupils.reduce((sum, r) => sum + r.owed, 0),
    owing: pupils.filter((r) => r.owed > 0).length,
  };
}
