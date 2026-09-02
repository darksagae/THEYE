import { GlassCard, GlassGrid, GlassKpiCard, resource, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount, formatMoney } from "../lib/product.ts";

export const dynamic = "force-dynamic";

interface Lease extends Record<string, unknown> {
  id: number;
  branch?: string;
  rent: number;
  active: number;
}

interface Ticket extends Record<string, unknown> {
  id: number;
  closed_at: string | null;
}

/**
 * A landlord's dashboard, not a till's.
 *
 * The portal omits a metric whose table this company has not got, so there is
 * no stock or shift tile here. What is added is the two figures a rent roll
 * turns on: what is contracted each month, and what is still to be fixed.
 */
export default async function Dashboard() {
  return (
    <Page
      path="/"
      load={async (s) => ({
        sum: await summary(s),
        leases: await resource<Lease>("leases", s).catch(() => []),
        tickets: await resource<Ticket>("maintenance", s).catch(() => []),
      })}
    >
      {({ sum, leases, tickets }) => {
        const sitting = leases.filter((l) => Number(l.active) === 1);
        const contracted = sitting.reduce((t, l) => t + Number(l.rent ?? 0), 0);
        const open = tickets.filter((t) => !t.closed_at);
        return (
          <>
            <GlassGrid>
              {"salesToday" in sum ? (
                <GlassKpiCard
                  label="Rent taken today"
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
                label="Contracted monthly"
                value={formatMoney(contracted)}
                delta={`${formatCount(sitting.length)} sitting tenants`}
              />
              <GlassKpiCard
                label="Open repairs"
                value={formatCount(open.length)}
                direction={open.length > 0 ? "down" : "up"}
              />
              {"expensesMonth" in sum ? (
                <GlassKpiCard
                  label="Spent this month"
                  value={formatMoney(sum.expensesMonth)}
                />
              ) : null}
            </GlassGrid>

            <GlassCard
              title="This is the web copy"
              note="Everything here came from the office's last sync. The office
                    machine is still where the records live, and nothing on this
                    page can change them."
            />
          </>
        );
      }}
    </Page>
  );
}
