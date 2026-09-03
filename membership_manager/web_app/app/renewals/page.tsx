import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { daysUntil, formatCount, formatDay, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Sub extends Record<string, unknown> {
  id: number;
  branch?: string;
  member_id: number;
  plan_id: number;
  starts_on: string;
  ends_on: string;
  price: number;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  member_no?: string;
  phone?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * Who is about to lapse, and who already has.
 *
 * The floor that matters here is a different one from the schools' and the
 * landlord's: a member's *latest* subscription decides their standing, not
 * every subscription they have ever held. Listing each row would put somebody
 * who renewed last week on the lapsed list because a subscription from two
 * years ago also expired.
 */
export default async function Renewals() {
  return (
    <Page
      path="/renewals"
      load={async (s) => ({
        subs: await resource<Sub>("subscriptions", s),
        members: await resource<Named>("members", s),
        plans: await resource<Named>("plans", s),
      })}
    >
      {({ subs, members, plans }) => {
        const member = new Map(members.map((m) => [key(m.branch, m.id), m]));
        const plan = new Map(plans.map((p) => [key(p.branch, p.id), p.name]));

        // One row per member: the subscription that runs longest.
        const latest = new Map<string, Sub>();
        for (const s of subs) {
          const k = key(s.branch, s.member_id);
          const held = latest.get(k);
          if (
            !held ||
            String(s.ends_on).localeCompare(String(held.ends_on)) > 0
          ) {
            latest.set(k, s);
          }
        }

        const rows = [...latest.values()]
          .map((s) => ({ sub: s, left: daysUntil(s.ends_on) }))
          .filter((r) => r.left !== null)
          .sort((a, b) => (a.left ?? 0) - (b.left ?? 0));

        const lapsed = rows.filter((r) => (r.left ?? 0) < 0);
        const soon = rows.filter((r) => (r.left ?? 0) >= 0 && (r.left ?? 0) <= 7);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Lapsed" value={formatCount(lapsed.length)} />
              <GlassKpiCard label="Lapsing this week" value={formatCount(soon.length)} />
              <GlassKpiCard
                label="Current"
                value={formatCount(rows.length - lapsed.length)}
              />
            </GlassGrid>

            <GlassCard
              title="Renewals"
              note="One line per member, showing their longest-running
                    subscription. Somebody who renewed early is current, even
                    though an older subscription of theirs has expired."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={rows}
                  rowKey={(r) => key(r.sub.branch, r.sub.id)}
                  empty="No subscriptions have synced yet."
                  columns={[
                    {
                      key: "member",
                      header: "Member",
                      cell: (r) => {
                        const m = member.get(key(r.sub.branch, r.sub.member_id));
                        return m
                          ? `${m.name}${m.member_no ? ` (${m.member_no})` : ""}`
                          : `#${r.sub.member_id}`;
                      },
                    },
                    {
                      key: "phone",
                      header: "Phone",
                      cell: (r) =>
                        member.get(key(r.sub.branch, r.sub.member_id))?.phone || "—",
                    },
                    {
                      key: "plan",
                      header: "Plan",
                      cell: (r) =>
                        plan.get(key(r.sub.branch, r.sub.plan_id)) ?? `#${r.sub.plan_id}`,
                    },
                    {
                      key: "ends",
                      header: "Ends",
                      cell: (r) => formatDay(r.sub.ends_on),
                    },
                    {
                      key: "state",
                      header: "Standing",
                      cell: (r) => {
                        const d = r.left ?? 0;
                        if (d < 0)
                          return (
                            <GlassChip tone="error">
                              lapsed {Math.abs(d)}d ago
                            </GlassChip>
                          );
                        if (d <= 7)
                          return <GlassChip tone="warning">{d}d left</GlassChip>;
                        return <GlassChip tone="success">{d}d left</GlassChip>;
                      },
                    },
                    {
                      key: "price",
                      header: "Paid",
                      numeric: true,
                      cell: (r) => formatMoney(r.sub.price),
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
