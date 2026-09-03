import { GlassCard, GlassGrid, GlassKpiCard, arrears, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount, formatMoney } from "../lib/product.ts";

export const dynamic = "force-dynamic";

/**
 * A school's dashboard, not a till's.
 *
 * The portal now omits a metric whose table the company does not have, so
 * there is no "Low stock: 0" here — the tile is absent because a school has
 * no such concept, which is a different thing from having none today.
 *
 * Arrears is asked for separately and allowed to fail on its own: a bursar
 * whose fee items have not synced should still see the roll and the term's
 * takings rather than an error where the whole page was.
 */
export default async function Dashboard() {
  return (
    <Page
      path="/"
      load={async (s) => ({
        sum: await summary(s),
        owed: await arrears(s).catch(() => null),
      })}
    >
      {({ sum, owed }) => (
        <>
          <GlassGrid>
            {"pupilsOnRoll" in sum ? (
              <GlassKpiCard
                label="Pupils on roll"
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
            {owed ? (
              <GlassKpiCard
                label="Fees outstanding"
                value={formatMoney(owed.totalOwed)}
                delta={`${formatCount(owed.owing)} pupils owing`}
                direction={owed.owing > 0 ? "down" : "up"}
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
