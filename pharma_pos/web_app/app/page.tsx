import { GlassGrid, GlassKpiCard, GlassCard, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount, formatMoney } from "../lib/product.ts";

export const dynamic = "force-dynamic";

export default async function Dashboard() {
  return (
    <Page path="/" load={(s) => summary(s)}>
      {(data) => (
        <>
          <GlassGrid>
            {/*
              Rendered from the keys that arrived rather than from a fixed
              list. The portal omits a metric whose table this company does
              not have, so a tile is missing rather than reading nought — and
              a pharmacy that genuinely has no loans open still sees zero,
              which is the true answer.
            */}
            {"salesToday" in data ? (
              <GlassKpiCard
                label="Takings today"
                value={formatMoney(data.salesToday)}
              />
            ) : null}
            {"salesWeek" in data ? (
              <GlassKpiCard
                label="Takings this week"
                value={formatMoney(data.salesWeek)}
              />
            ) : null}
            {"loansOutstanding" in data ? (
              <GlassKpiCard
                label="Owed on credit"
                value={formatMoney(data.loansOutstanding)}
              />
            ) : null}
            {"expensesMonth" in data ? (
              <GlassKpiCard
                label="Spent this month"
                value={formatMoney(data.expensesMonth)}
              />
            ) : null}
            {"lowStock" in data ? (
              <GlassKpiCard
                label="Below reorder level"
                value={formatCount(data.lowStock)}
              />
            ) : null}
            {"onShift" in data ? (
              <GlassKpiCard
                label="On shift now"
                value={formatCount(data.onShift)}
              />
            ) : null}
          </GlassGrid>

          <GlassCard
            title="This is the web copy"
            note="Everything here came from the counter's last sync. The
                  machine at the counter is still where the records live, and
                  nothing on this page can change them."
            className="glass-card"
          />
        </>
      )}
    </Page>
  );
}
