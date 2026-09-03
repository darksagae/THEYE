import { GlassCard, GlassGrid, GlassKpiCard, resource } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount } from "../lib/product.ts";

export const dynamic = "force-dynamic";

interface Target extends Record<string, unknown> {
  status: string;
  scheduled_for: string | null;
  attempts: number;
  last_error: string;
}

interface Post extends Record<string, unknown> {
  status: string;
}

/**
 * A dashboard with no money on it.
 *
 * This product keeps no journal, so the portal's summary would be empty here
 * — and asking for it and rendering nothing would be worse than not asking.
 * What matters instead is the queue: what is waiting, and what has stuck.
 */
export default async function Dashboard() {
  return (
    <Page
      path="/"
      load={async (s) => ({
        posts: await resource<Post>("posts", s),
        targets: await resource<Target>("schedule", s).catch(() => []),
      })}
    >
      {({ posts, targets }) => {
        const waiting = targets.filter((t) =>
          ["draft", "queued", "scheduled"].includes(String(t.status)),
        );
        const sent = targets.filter((t) => String(t.status) === "sent");
        // A target with a recorded error is stuck whether or not the status
        // says so — the worker records the reason before it gives up, and that
        // is the row somebody has to look at.
        const stuck = targets.filter(
          (t) => String(t.status) === "failed" || String(t.last_error || "") !== "",
        );

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Posts" value={formatCount(posts.length)} />
              <GlassKpiCard label="Waiting to go out" value={formatCount(waiting.length)} />
              <GlassKpiCard label="Sent" value={formatCount(sent.length)} />
              <GlassKpiCard
                label="Stuck"
                value={formatCount(stuck.length)}
                direction={stuck.length > 0 ? "down" : "up"}
                delta={stuck.length > 0 ? "needs a look" : undefined}
              />
            </GlassGrid>

            <GlassCard
              title="This is the web copy"
              note="Everything here came from the desktop's last sync. The
                    worker that actually posts runs from there, so a queued item
                    shown here may already have gone out."
            />
          </>
        );
      }}
    </Page>
  );
}
