import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Metric extends Record<string, unknown> {
  id: number;
  branch?: string;
  target_id: number;
  metric: string;
  value: number;
  captured_at: string;
}

interface Target extends Record<string, unknown> {
  id: number;
  branch?: string;
  post_id: number;
  channel_id: number;
}

interface Post extends Record<string, unknown> {
  id: number;
  branch?: string;
  title: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * How the posts did.
 *
 * Only the **latest** reading of each metric per target is shown. The worker
 * captures repeatedly, so a table of every row would list the same post's
 * likes a dozen times and summing them would report a number nothing in the
 * world matches.
 */
export default async function Performance() {
  return (
    <Page
      path="/performance"
      load={async (s) => ({
        metrics: await resource<Metric>("metrics", s),
        targets: await resource<Target>("schedule", s).catch(() => []),
        posts: await resource<Post>("posts", s).catch(() => []),
      })}
    >
      {({ metrics, targets, posts }) => {
        const target = new Map(targets.map((t) => [key(t.branch, t.id), t]));
        const title = new Map(posts.map((p) => [key(p.branch, p.id), p.title]));

        const latest = new Map<string, Metric>();
        for (const m of metrics) {
          const k = `${key(m.branch, m.target_id)}::${m.metric}`;
          const held = latest.get(k);
          if (
            !held ||
            String(m.captured_at).localeCompare(String(held.captured_at)) > 0
          ) {
            latest.set(k, m);
          }
        }
        const rows = [...latest.values()].sort(
          (a, b) => Number(b.value ?? 0) - Number(a.value ?? 0),
        );

        const totals = new Map<string, number>();
        for (const m of rows) {
          const k = String(m.metric);
          totals.set(k, (totals.get(k) ?? 0) + Number(m.value ?? 0));
        }

        return (
          <>
            <GlassGrid>
              {[...totals.entries()].slice(0, 4).map(([metric, value]) => (
                <GlassKpiCard
                  key={metric}
                  label={metric}
                  value={formatCount(value)}
                />
              ))}
            </GlassGrid>

            <GlassCard
              title="Performance"
              note="The most recent reading of each figure, per post and channel.
                    The worker captures these repeatedly; older readings are kept
                    but not shown, because adding them up would report a number
                    nothing in the world matches."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={rows}
                  rowKey={(r) => `${key(r.branch, r.target_id)}::${r.metric}`}
                  empty="Nothing has been measured yet."
                  columns={[
                    {
                      key: "post",
                      header: "Post",
                      cell: (r) => {
                        const t = target.get(key(r.branch, r.target_id));
                        return t
                          ? title.get(key(t.branch, t.post_id)) || `#${t.post_id}`
                          : `target #${r.target_id}`;
                      },
                    },
                    {
                      key: "channel",
                      header: "Channel",
                      cell: (r) => {
                        const t = target.get(key(r.branch, r.target_id));
                        return t ? `#${t.channel_id}` : "—";
                      },
                    },
                    { key: "metric", header: "Figure", cell: (r) => r.metric },
                    {
                      key: "value",
                      header: "Value",
                      numeric: true,
                      cell: (r) => formatCount(r.value),
                    },
                    {
                      key: "at",
                      header: "Read at",
                      cell: (r) => formatWhen(r.captured_at),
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
