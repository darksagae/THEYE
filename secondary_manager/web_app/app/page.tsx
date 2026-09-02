import { GlassCard, GlassGrid, GlassKpiCard, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount, formatMoney } from "../lib/product.ts";

export const dynamic = "force-dynamic";

/**
 * A school's dashboard, not a till's.
 *
 * There is no arrears tile here, unlike the primary school's: secondary
 * charges its fee items per term rather than per class, so the portal's
 * arrears query does not describe this product and a figure from it would be
 * a confident wrong answer.
 */
export default async function Dashboard() {
  return (
    <Page path="/" load={(s) => summary(s)}>
      {(sum) => (
        <>
          <GlassGrid>
            {"pupilsOnRoll" in sum ? (
              <GlassKpiCard
                label="Students on roll"
                value={formatCount(sum.pupilsOnRoll)}
              />
            ) : null}
            {"salesToday" in sum ? (
              <GlassKpiCard
                label="Fees collected today"
                value={formatMoney(sum.salesToday)}
              />
            ) : null}
            {"salesWeek" in sum ? (
              <GlassKpiCard
                label="Collected this week"
                value={formatMoney(sum.salesWeek)}
              />
            ) : null}
            {"expensesMonth" in sum ? (
              <GlassKpiCard
                label="Spent this month"
                value={formatMoney(sum.expensesMonth)}
              />
            ) : null}
          </GlassGrid>

          <GlassCard
            title="This is the web copy"
            note="Everything here came from the school office's last sync. The
                  office machine is still where the records live, and nothing on
                  this page can change them."
          />
        </>
      )}
    </Page>
  );
}
