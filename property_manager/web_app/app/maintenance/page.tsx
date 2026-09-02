import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Ticket extends Record<string, unknown> {
  id: number;
  branch?: string;
  unit_id: number;
  summary: string;
  cost: number;
  raised_at: string;
  closed_at: string | null;
}

interface Unit extends Record<string, unknown> {
  id: number;
  branch?: string;
  label: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Maintenance() {
  return (
    <Page
      path="/maintenance"
      load={async (s) => ({
        tickets: await resource<Ticket>("maintenance", s),
        units: await resource<Unit>("units", s),
      })}
    >
      {({ tickets, units }) => {
        const unit = new Map(units.map((u) => [key(u.branch, u.id), u.label]));
        const open = tickets.filter((t) => !t.closed_at);
        const spent = tickets
          .filter((t) => t.closed_at)
          .reduce((t, r) => t + Number(r.cost ?? 0), 0);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Open" value={formatCount(open.length)} />
              <GlassKpiCard
                label="Closed"
                value={formatCount(tickets.length - open.length)}
              />
              <GlassKpiCard label="Spent on repairs" value={formatMoney(spent)} />
            </GlassGrid>

            <GlassCard
              title="Maintenance"
              note="What has been reported and what it cost. Only closed
                    tickets count toward the total — an open one has not been
                    paid for yet, and counting it would overstate what has gone
                    out."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={tickets}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="Nothing has been reported, or nothing has synced yet."
                  columns={[
                    {
                      key: "raised",
                      header: "Raised",
                      cell: (r) => formatWhen(r.raised_at),
                    },
                    {
                      key: "unit",
                      header: "Unit",
                      cell: (r) => unit.get(key(r.branch, r.unit_id)) ?? `#${r.unit_id}`,
                    },
                    { key: "what", header: "Reported", cell: (r) => r.summary },
                    {
                      key: "state",
                      header: "State",
                      cell: (r) =>
                        r.closed_at ? (
                          <GlassChip tone="success">closed</GlassChip>
                        ) : (
                          <GlassChip tone="warning">open</GlassChip>
                        ),
                    },
                    {
                      key: "cost",
                      header: "Cost",
                      numeric: true,
                      cell: (r) =>
                        Number(r.cost) > 0 ? formatMoney(r.cost) : "—",
                    },
                  ]}
                />
              </div>
            </GlassCard>
          </>
        );
      }}
    </Page>
  );
}
