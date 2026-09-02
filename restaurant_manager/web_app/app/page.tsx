import { GlassCard, GlassGrid, GlassKpiCard, resource, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount, formatMoney, minutesOpen } from "../lib/product.ts";

export const dynamic = "force-dynamic";

interface Order extends Record<string, unknown> {
  status: string;
  kind: string;
  opened_at: string;
  closed_at: string | null;
}

export default async function Dashboard() {
  return (
    <Page
      path="/"
      load={async (s) => ({
        sum: await summary(s),
        orders: await resource<Order>("orders", s).catch(() => []),
      })}
    >
      {({ sum, orders }) => {
        const live = orders.filter(
          (o) => !["paid", "void"].includes(String(o.status)),
        );
        const served = orders
          .map((o) => minutesOpen(o.opened_at, o.closed_at))
          .filter((m): m is number => m !== null);
        // A mean turnaround over no closed tickets is not zero — a kitchen
        // that has not served anybody yet has no turnaround at all.
        const turnaround =
          served.length > 0
            ? `${Math.round(served.reduce((a, b) => a + b, 0) / served.length)} min`
            : "—";

        return (
          <>
            <GlassGrid>
              {"salesToday" in sum ? (
                <GlassKpiCard
                  label="Taken today"
                  value={formatMoney(sum.salesToday)}
                />
              ) : null}
              {"salesWeek" in sum ? (
                <GlassKpiCard
                  label="Taken this week"
                  value={formatMoney(sum.salesWeek)}
                />
              ) : null}
              <GlassKpiCard
                label="Tickets still open"
                value={formatCount(live.length)}
              />
              <GlassKpiCard label="Average turnaround" value={turnaround} />
              {"expensesMonth" in sum ? (
                <GlassKpiCard
                  label="Spent this month"
                  value={formatMoney(sum.expensesMonth)}
                />
              ) : null}
            </GlassGrid>

            <GlassCard
              title="This is the web copy"
              note="Everything here came from the terminal's last sync. A ticket
                    shown as open may already have been served — the kitchen
                    screen in the room is what the staff are working from."
            />
          </>
        );
      }}
    </Page>
  );
}
