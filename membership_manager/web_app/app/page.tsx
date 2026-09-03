import { GlassCard, GlassGrid, GlassKpiCard, resource, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { daysUntil, formatCount, formatMoney } from "../lib/product.ts";

export const dynamic = "force-dynamic";

interface Sub extends Record<string, unknown> {
  id: number;
  branch?: string;
  member_id: number;
  ends_on: string;
}

interface CheckIn extends Record<string, unknown> {
  at: string;
  allowed: number;
}

export default async function Dashboard() {
  return (
    <Page
      path="/"
      load={async (s) => ({
        sum: await summary(s),
        subs: await resource<Sub>("subscriptions", s).catch(() => []),
        visits: await resource<CheckIn>("check-ins", s).catch(() => []),
      })}
    >
      {({ sum, subs, visits }) => {
        // A member is current if any of their subscriptions still has days on
        // it. Counting subscriptions instead would count somebody who renewed
        // early twice.
        const current = new Set<number>();
        const lapsing = new Set<number>();
        for (const s of subs) {
          const left = daysUntil(s.ends_on);
          if (left === null || left < 0) continue;
          current.add(Number(s.member_id));
          if (left <= 7) lapsing.add(Number(s.member_id));
        }
        // Somebody who has already renewed is not lapsing, even though the old
        // subscription is inside its last week.
        for (const s of subs) {
          const left = daysUntil(s.ends_on);
          if (left !== null && left > 7) lapsing.delete(Number(s.member_id));
        }

        const today = new Date().toISOString().slice(0, 10);
        const todayVisits = visits.filter((v) =>
          String(v.at).startsWith(today),
        ).length;

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Members current" value={formatCount(current.size)} />
              <GlassKpiCard
                label="Lapsing within a week"
                value={formatCount(lapsing.size)}
                direction={lapsing.size > 0 ? "down" : "up"}
              />
              <GlassKpiCard label="Through the door today" value={formatCount(todayVisits)} />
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
              {"expensesMonth" in sum ? (
                <GlassKpiCard
                  label="Spent this month"
                  value={formatMoney(sum.expensesMonth)}
                />
              ) : null}
            </GlassGrid>

            <GlassCard
              title="This is the web copy"
              note="Everything here came from the front desk's last sync. The
                    desk machine is still where the records live, and nothing on
                    this page can change them."
            />
          </>
        );
      }}
    </Page>
  );
}
