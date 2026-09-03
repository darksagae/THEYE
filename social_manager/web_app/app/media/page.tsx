import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatBytes, formatCount } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Media extends Record<string, unknown> {
  id: number;
  branch?: string;
  filename: string;
  is_video: number;
  bytes: number;
  width: number;
  height: number;
  remote_url: string;
}

/**
 * The library, as a list rather than as thumbnails.
 *
 * The files themselves live on the desktop and in the worker's bucket; what
 * syncs is the row describing them. Rendering `remote_url` as an image here
 * would show pictures for the ones already uploaded and broken frames for the
 * ones still local, which reads as a fault rather than as a fact.
 */
export default async function MediaLibrary() {
  return (
    <Page path="/media" load={(s) => resource<Media>("media", s)}>
      {(rows) => {
        const videos = rows.filter((r) => Number(r.is_video) === 1);
        const held = rows.reduce((t, r) => t + Number(r.bytes ?? 0), 0);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Files" value={formatCount(rows.length)} />
              <GlassKpiCard label="Videos" value={formatCount(videos.length)} />
              <GlassKpiCard label="Held" value={formatBytes(held)} />
            </GlassGrid>

            <GlassCard
              title="Media"
              note="What the library holds. The files live on the desktop and in
                    the worker's storage; this is the record of them."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={rows}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No media has synced yet."
                  columns={[
                    { key: "name", header: "File", cell: (r) => r.filename },
                    {
                      key: "kind",
                      header: "Kind",
                      cell: (r) =>
                        Number(r.is_video) === 1 ? (
                          <GlassChip>video</GlassChip>
                        ) : (
                          <GlassChip>image</GlassChip>
                        ),
                    },
                    {
                      key: "size",
                      header: "Size",
                      cell: (r) =>
                        Number(r.width) > 0
                          ? `${r.width}×${r.height}`
                          : "—",
                    },
                    {
                      key: "bytes",
                      header: "Weight",
                      numeric: true,
                      cell: (r) => formatBytes(r.bytes),
                    },
                    {
                      key: "uploaded",
                      header: "Uploaded",
                      cell: (r) =>
                        String(r.remote_url ?? "") ? (
                          <GlassChip tone="success">yes</GlassChip>
                        ) : (
                          <GlassChip tone="warning">local only</GlassChip>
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
