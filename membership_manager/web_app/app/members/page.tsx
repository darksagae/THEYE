import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { daysUntil, formatCount, formatDay } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Member extends Record<string, unknown> {
  id: number;
  branch?: string;
  member_no: string;
  name: string;
  joined_at: string;
  active: number;
}

interface Sub extends Record<string, unknown> {
  branch?: string;
  member_id: number;
  ends_on: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Members() {
  return (
    <Page
      path="/members"
      load={async (s) => ({
        members: await resource<Member>("members", s),
        subs: await resource<Sub>("subscriptions", s).catch(() => []),
      })}
    >
      {({ members, subs }) => {
        const runsTo = new Map<string, string>();
        for (const s of subs) {
          const k = key(s.branch, s.member_id);
          const held = runsTo.get(k);
          if (!held || String(s.ends_on).localeCompare(held) > 0) {
            runsTo.set(k, String(s.ends_on));
          }
        }
        const onBooks = members.filter((m) => Number(m.active) === 1);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="On the books" value={formatCount(onBooks.length)} />
              <GlassKpiCard
                label="Left"
                value={formatCount(members.length - onBooks.length)}
              />
            </GlassGrid>

            <GlassCard
              title="Members"
              note="Everyone on the books, with when their membership runs to."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={onBooks}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No members have synced yet."
                  columns={[
                    { key: "no", header: "Member no.", cell: (r) => r.member_no },
                    { key: "name", header: "Name", cell: (r) => r.name },
                    {
                      key: "joined",
                      header: "Joined",
                      cell: (r) => formatDay(r.joined_at),
                    },
                    {
                      key: "until",
                      header: "Runs to",
                      cell: (r) => {
                        const end = runsTo.get(key(r.branch, r.id));
                        if (!end)
                          // On the books but never subscribed. Worth saying:
                          // they are not lapsed, they never started.
                          return <GlassChip tone="warning">no subscription</GlassChip>;
                        const left = daysUntil(end) ?? 0;
                        return (
                          <GlassChip tone={left < 0 ? "error" : "success"}>
                            {formatDay(end)}
                          </GlassChip>
                        );
                      },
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
