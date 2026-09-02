import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Teacher extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  phone: string;
  active: number;
}

/**
 * The teaching staff — which is a different table from `staff`.
 *
 * `teachers` carries a name and a phone number and syncs. `staff` carries
 * usernames and password hashes and never leaves the office machine. Keeping
 * that distinction visible is why this page exists and a Staff page does not.
 */
export default async function Teachers() {
  return (
    <Page path="/teachers" load={(s) => resource<Teacher>("teachers", s)}>
      {(rows) => {
        const teaching = rows.filter((r) => Number(r.active) === 1);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Teaching" value={formatCount(teaching.length)} />
              <GlassKpiCard
                label="Left"
                value={formatCount(rows.length - teaching.length)}
              />
            </GlassGrid>

            <GlassCard
              title="Teachers"
              note="The teaching staff and how to reach them. This is not the
                    sign-in list — that table holds passwords and never leaves
                    the office machine."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={rows}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No teachers have synced yet."
                  columns={[
                    { key: "name", header: "Name", cell: (r) => r.name },
                    { key: "phone", header: "Phone", cell: (r) => r.phone || "—" },
                    {
                      key: "state",
                      header: "Standing",
                      cell: (r) =>
                        Number(r.active) === 1 ? (
                          <GlassChip tone="success">teaching</GlassChip>
                        ) : (
                          <GlassChip>left</GlassChip>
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
