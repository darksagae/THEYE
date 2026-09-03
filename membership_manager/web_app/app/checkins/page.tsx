import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface CheckIn extends Record<string, unknown> {
  id: number;
  branch?: string;
  member_id: number;
  at: string;
  allowed: number;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  member_no?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * Who came through the door, and who was turned away.
 *
 * Read-only by construction: a check-in made from a browser somewhere else is
 * not a check-in. The Front Desk screen at the door is where that happens.
 */
export default async function CheckIns() {
  return (
    <Page
      path="/checkins"
      load={async (s) => ({
        visits: await resource<CheckIn>("check-ins", s),
        members: await resource<Named>("members", s),
      })}
    >
      {({ visits, members }) => {
        const member = new Map(members.map((m) => [key(m.branch, m.id), m]));
        const refused = visits.filter((v) => Number(v.allowed) === 0);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Visits shown" value={formatCount(visits.length)} />
              <GlassKpiCard
                label="Turned away"
                value={formatCount(refused.length)}
                direction={refused.length > 0 ? "down" : "up"}
              />
            </GlassGrid>

            <GlassCard
              title="Check-ins"
              note="Everybody the door has seen, newest first. A refusal is not
                    a fault — it is a lapsed membership meeting the gate, and
                    the Renewals page says whose."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={visits}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No check-ins have synced yet."
                  columns={[
                    { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                    {
                      key: "member",
                      header: "Member",
                      cell: (r) => {
                        const m = member.get(key(r.branch, r.member_id));
                        return m
                          ? `${m.name}${m.member_no ? ` (${m.member_no})` : ""}`
                          : `#${r.member_id}`;
                      },
                    },
                    {
                      key: "allowed",
                      header: "At the gate",
                      cell: (r) =>
                        Number(r.allowed) === 1 ? (
                          <GlassChip tone="success">let in</GlassChip>
                        ) : (
                          <GlassChip tone="error">turned away</GlassChip>
                        ),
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
