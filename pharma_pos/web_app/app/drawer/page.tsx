import { GlassCard, GlassChip, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Reconciliation extends Record<string, unknown> {
  id: number;
  branch?: string;
  at: string;
  operator: string;
  expected: number;
  counted: number;
  variance: number;
}

export default async function CashDrawer() {
  return (
    <Page path="/drawer" load={(s) => resource<Reconciliation>("drawer", s)}>
      {(rows) => (
        <GlassCard
          title="Cash drawer"
          note="Every count against what the till expected. A variance is not
                an accusation — it is the number worth asking about."
        >
          <div style={{ marginTop: 16 }}>
            <GlassTable
              rows={rows}
              rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
              empty="No drawer counts have synced yet."
              columns={[
                { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                { key: "who", header: "Counted by", cell: (r) => r.operator },
                {
                  key: "expected",
                  header: "Expected",
                  numeric: true,
                  cell: (r) => formatMoney(r.expected),
                },
                {
                  key: "counted",
                  header: "Counted",
                  numeric: true,
                  cell: (r) => formatMoney(r.counted),
                },
                {
                  key: "variance",
                  header: "Variance",
                  numeric: true,
                  cell: (r) => {
                    const v = Number(r.variance ?? 0);
                    if (v === 0) return <GlassChip tone="success">exact</GlassChip>;
                    return (
                      <GlassChip tone={v < 0 ? "error" : "warning"}>
                        {v > 0 ? "+" : ""}
                        {formatMoney(v)}
                      </GlassChip>
                    );
                  },
                },
              ]}
            />
          </div>
        </GlassCard>
      )}
    </Page>
  );
}
