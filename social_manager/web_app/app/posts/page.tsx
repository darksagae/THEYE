import { GlassCard, GlassChip, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Post extends Record<string, unknown> {
  id: number;
  branch?: string;
  title: string;
  body: string;
  status: string;
  created_at: string;
  created_by: string;
  source_product: string | null;
  source_table: string | null;
}

export default async function Posts() {
  return (
    <Page path="/posts" load={(s) => resource<Post>("posts", s)}>
      {(rows) => (
        <GlassCard
          title="Posts"
          note="Everything written, newest first. A post that names a source was
                raised automatically by another THEYE product rather than typed
                by somebody."
        >
          <div style={{ marginTop: 16 }}>
            <GlassTable
              rows={rows}
              rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
              empty="No posts have synced yet."
              columns={[
                {
                  key: "title",
                  header: "Title",
                  cell: (r) => r.title || "(untitled)",
                },
                {
                  key: "body",
                  header: "Body",
                  cell: (r) => {
                    const b = String(r.body ?? "");
                    // Truncated with an ellipsis, not wrapped: a table row is
                    // not where somebody reads a caption, and a full one would
                    // push every other column off the screen.
                    return b.length > 90 ? `${b.slice(0, 90)}…` : b || "—";
                  },
                },
                {
                  key: "status",
                  header: "Status",
                  cell: (r) => <GlassChip>{String(r.status)}</GlassChip>,
                },
                {
                  key: "source",
                  header: "Raised by",
                  cell: (r) =>
                    r.source_product ? (
                      <GlassChip tone="success">{String(r.source_product)}</GlassChip>
                    ) : (
                      r.created_by || "—"
                    ),
                },
                {
                  key: "at",
                  header: "Written",
                  cell: (r) => formatWhen(r.created_at),
                },
              ]}
            />
          </div>
        </GlassCard>
      )}
    </Page>
  );
}
