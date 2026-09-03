import { GlassCard, GlassGrid, GlassKpiCard, books, summary } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

/**
 * What a manager wants in one glance: what came in, what it cost, what is
 * left. The Books page has the trial balance; this has the answer.
 */
export default async function ManagerStats() {
  return (
    <Page
      path="/stats"
      load={async (s) => ({ b: await books(s), sum: await summary(s) })}
    >
      {({ b, sum }) => {
        const gross = b.revenue - b.costOfSales;
        const net = gross - b.expenses;
        // A margin on no revenue is not zero, it is unanswerable. Showing
        // "0%" for a shop that has not opened yet reads as a bad month.
        const margin =
          b.revenue > 0 ? `${((gross / b.revenue) * 100).toFixed(1)}%` : "—";
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Revenue" value={formatMoney(b.revenue)} />
              <GlassKpiCard label="Gross profit" value={formatMoney(gross)} />
              <GlassKpiCard label="Gross margin" value={margin} />
              <GlassKpiCard
                label="Net after expenses"
                value={formatMoney(net)}
                delta={net < 0 ? "running at a loss" : undefined}
                direction={net < 0 ? "down" : "up"}
              />
              <GlassKpiCard
                label="Takings today"
                value={formatMoney(sum.salesToday ?? 0)}
              />
              <GlassKpiCard
                label="Takings this week"
                value={formatMoney(sum.salesWeek ?? 0)}
              />
            </GlassGrid>

            <GlassCard
              title="Where the money went"
              note="Revenue less cost of sales is gross profit; less expenses is
                    what the business actually kept. Every figure comes from the
                    journal, so it reconciles with the trial balance on the
                    Books page."
            />
          </>
        );
      }}
    </Page>
  );
}
