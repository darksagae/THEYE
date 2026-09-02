import { GlassCard, GlassGrid, GlassKpiCard, resource, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount, formatMoney } from "../lib/product.ts";

export const dynamic = "force-dynamic";

interface Enrolment extends Record<string, unknown> {
  branch?: string;
  student_id: number;
  semester_id: number;
  score: number | null;
}

export default async function Dashboard() {
  return (
    <Page
      path="/"
      load={async (s) => ({
        sum: await summary(s),
        enrolments: await resource<Enrolment>("enrolments", s).catch(() => []),
      })}
    >
      {({ sum, enrolments }) => {
        const ungraded = enrolments.filter((e) => e.score === null);
        return (
          <>
            <GlassGrid>
              {"pupilsOnRoll" in sum ? (
                <GlassKpiCard
                  label="Students on roll"
                  value={formatCount(sum.pupilsOnRoll)}
                />
              ) : null}
              <GlassKpiCard
                label="Course enrolments"
                value={formatCount(enrolments.length)}
              />
              <GlassKpiCard
                label="Awaiting a mark"
                value={formatCount(ungraded.length)}
                direction={ungraded.length > 0 ? "down" : "up"}
              />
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
              note="Everything here came from the registry's last sync. The
                    registry machine is still where the records live, and
                    nothing on this page can change them."
            />
          </>
        );
      }}
    </Page>
  );
}
