import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Target extends Record<string, unknown> {
  id: number;
  branch?: string;
  post_id: number;
  channel_id: number;
  caption: string;
  scheduled_for: string | null;
  status: string;
  attempts: number;
  last_error: string;
  sent_at: string | null;
}

interface Post extends Record<string, unknown> {
  id: number;
  branch?: string;
  title: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

const TONE: Record<string, "success" | "warning" | "error" | undefined> = {
  sent: "success",
  failed: "error",
  queued: "warning",
  scheduled: "warning",
  draft: undefined,
};

/**
 * What is going out, and what has stopped.
 *
 * The channel is shown as an id rather than a name on purpose: `channels`
 * holds the OAuth linkage and is deliberately absent from the sync's
 * allowlist, so no name for it ever reaches the cloud. Saying "#3" is honest;
 * inventing a label would not be.
 */
export default async function Queue() {
  return (
    <Page
      path="/queue"
      load={async (s) => ({
        targets: await resource<Target>("schedule", s),
        posts: await resource<Post>("posts", s).catch(() => []),
      })}
    >
      {({ targets, posts }) => {
        const title = new Map(posts.map((p) => [key(p.branch, p.id), p.title]));
        const stuck = targets.filter(
          (t) => String(t.status) === "failed" || String(t.last_error || "") !== "",
        );
        const waiting = targets.filter((t) =>
          ["draft", "queued", "scheduled"].includes(String(t.status)),
        );
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Waiting" value={formatCount(waiting.length)} />
              <GlassKpiCard
                label="Stuck"
                value={formatCount(stuck.length)}
                direction={stuck.length > 0 ? "down" : "up"}
              />
              <GlassKpiCard
                label="Sent"
                value={formatCount(
                  targets.filter((t) => String(t.status) === "sent").length,
                )}
              />
            </GlassGrid>

            <GlassCard
              title="Queue"
              note="One line per channel a post is going to. The worker runs from
                    the desktop, so something shown as waiting here may already
                    have gone out — and the error, when there is one, is the
                    reason it did not."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={targets}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="Nothing is queued, or nothing has synced yet."
                  columns={[
                    {
                      key: "post",
                      header: "Post",
                      cell: (r) =>
                        title.get(key(r.branch, r.post_id)) || `#${r.post_id}`,
                    },
                    {
                      key: "channel",
                      header: "Channel",
                      cell: (r) => `#${r.channel_id}`,
                    },
                    {
                      key: "due",
                      header: "Due",
                      cell: (r) =>
                        r.scheduled_for ? formatWhen(r.scheduled_for) : "as soon as it can",
                    },
                    {
                      key: "status",
                      header: "Status",
                      cell: (r) => (
                        <GlassChip tone={TONE[String(r.status)]}>
                          {String(r.status)}
                        </GlassChip>
                      ),
                    },
                    {
                      key: "attempts",
                      header: "Tries",
                      numeric: true,
                      cell: (r) => String(r.attempts ?? 0),
                    },
                    {
                      key: "error",
                      header: "Last error",
                      cell: (r) => {
                        const e = String(r.last_error ?? "");
                        if (!e) return "—";
                        return (
                          <span className="glass-error">
                            {e.length > 80 ? `${e.slice(0, 80)}…` : e}
                          </span>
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
