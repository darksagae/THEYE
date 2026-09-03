import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, arrears } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

/**
 * Who owes the school money — the question a bursar actually asks.
 *
 * Computed at the portal rather than here: what a pupil owes is the fees
 * charged to their class minus what they have paid, a join across three
 * tables, and doing it in the browser would mean shipping every pupil and
 * every payment to it.
 */
export default async function Arrears() {
  return (
    <Page path="/arrears" load={(s) => arrears(s)}>
      {(data) => {
        const owing = data.pupils.filter((p) => p.owed > 0);
        const clear = data.pupils.length - owing.length;
        return (
          <>
            <GlassGrid>
              <GlassKpiCard
                label="Fees outstanding"
                value={formatMoney(data.totalOwed)}
              />
              <GlassKpiCard label="Pupils owing" value={formatCount(owing.length)} />
              <GlassKpiCard label="Paid up" value={formatCount(clear)} />
            </GlassGrid>

            <GlassCard
              title="Arrears"
              note="Fees charged to a pupil's class, less what has been paid.
                    A pupil who has paid ahead reads as nought rather than as a
                    credit — one parent paying early must not cancel out
                    another's debt in the total."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={owing}
                  rowKey={(r) => String(r.id)}
                  empty="Every pupil is paid up, or nothing has synced yet."
                  columns={[
                    {
                      key: "adm",
                      header: "Admission no.",
                      cell: (r) => r.admissionNo,
                    },
                    { key: "name", header: "Pupil", cell: (r) => r.name },
                    {
                      key: "class",
                      header: "Class",
                      cell: (r) =>
                        r.className ? (
                          <GlassChip>{r.className}</GlassChip>
                        ) : (
                          // A pupil with no class is charged nothing, which
                          // makes them look paid up. Saying so is the only way
                          // anybody finds out.
                          <GlassChip tone="warning">no class set</GlassChip>
                        ),
                    },
                    {
                      key: "charged",
                      header: "Charged",
                      numeric: true,
                      cell: (r) => formatMoney(r.charged),
                    },
                    {
                      key: "paid",
                      header: "Paid",
                      numeric: true,
                      cell: (r) => formatMoney(r.paid),
                    },
                    {
                      key: "owed",
                      header: "Owed",
                      numeric: true,
                      cell: (r) => formatMoney(r.owed),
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
