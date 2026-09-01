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

  const takings = await tolerant(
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
    { today: 0, week: 0 },
  );

  const loans = await tolerant(
    async () =>
      (
        await sql(
          `SELECT COALESCE(SUM(balance), 0) AS outstanding
             FROM loans WHERE status = 'open'${and}`,
          p,
        )
      )[0] as { outstanding: number },
    { outstanding: 0 },
  );

  const low = await tolerant(
    async () =>
      (
        await sql(
          `SELECT COUNT(*) AS n FROM products
            WHERE active = 1 AND stock_count <= low_stock_threshold${and}`,
          p,
        )
      )[0] as { n: number },
    { n: 0 },
  );

  const exp = await tolerant(
    async () =>
      (
        await sql(
          `SELECT COALESCE(SUM(amount), 0) AS m FROM expenses
            WHERE at::timestamptz >= date_trunc('month', now())${and}`,
          p,
        )
      )[0] as { m: number },
    { m: 0 },
  );

  const shift = await tolerant(
    async () =>
      (
        await sql(
          `SELECT COUNT(*) AS n FROM shifts WHERE logout_at IS NULL${and}`,
          p,
        )
      )[0] as { n: number },
    { n: 0 },
  );

  return {
    salesToday: n(takings.today),
    salesWeek: n(takings.week),
    loansOutstanding: n(loans.outstanding),
    lowStock: n(low.n),
    expensesMonth: n(exp.m),
    onShift: n(shift.n),
  };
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
