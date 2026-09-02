import { GlassCard, GlassChip, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Sale extends Record<string, unknown> {
  id: number;
  branch?: string;
  receipt_no: string;
  at: string;
  operator: string;
  channel: string;
  total: number;
  discount: number;
}

interface SaleItem extends Record<string, unknown> {
  sale_id: number;
  branch?: string;
  name: string;
  qty: number;
  unit_price: number;
  total: number;
}

/**
 * A sale's lines, keyed the way the cloud keys them.
 *
 * CloudSync gives every mirrored table a composite key of `(branch, id)`, so
 * a pharmacy syncing from two shops holds two sales numbered 41. Grouping the
 * lines by `sale_id` alone would file both shops' items under one receipt —
 * and the receipt would still add up to a plausible number, which is what
 * makes it worth keying properly rather than checking later.
 */
function lineKey(branch: unknown, saleId: unknown): string {
  return `${String(branch ?? "")}::${String(saleId ?? "")}`;
}

export default async function SalesLedger() {
  return (
    <Page
      path="/sales"
      load={async (s) => ({
        sales: await resource<Sale>("sales", s),
        items: await resource<SaleItem>("sale-items", s),
      })}
    >
      {({ sales, items }) => {
        const byS = new Map<string, SaleItem[]>();
        for (const it of items) {
          const k = lineKey(it.branch, it.sale_id);
          const list = byS.get(k);
          if (list) list.push(it);
          else byS.set(k, [it]);
        }

        return (
          <>
            <GlassCard
              title="Sales ledger"
              note="Every sale the counter has rung up and synced, newest first."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={sales}
                  rowKey={(r) => lineKey(r.branch, r.id)}
                  empty="Nothing has synced from the counter yet."
                  columns={[
                    {
                      key: "receipt",
                      header: "Receipt",
                      cell: (r) => r.receipt_no,
                    },
                    { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                    {
                      key: "who",
                      header: "Served by",
                      cell: (r) => r.operator,
                    },
                    {
                      key: "channel",
                      header: "Paid",
                      cell: (r) => <GlassChip>{r.channel}</GlassChip>,
                    },
                    {
                      key: "lines",
                      header: "Items",
                      cell: (r) => {
                        const lines = byS.get(lineKey(r.branch, r.id)) ?? [];
                        // The lines are the record; a ledger that can only
                        // show a total is a list of numbers.
                        return lines.length === 0
                          ? "—"
                          : lines
                              .map((l) => `${l.name} × ${l.qty}`)
                              .join(", ");
                      },
                    },
                    {
                      key: "discount",
                      header: "Discount",
                      numeric: true,
                      cell: (r) =>
                        Number(r.discount) > 0 ? formatMoney(r.discount) : "—",
                    },
                    {
                      key: "total",
                      header: "Total",
                      numeric: true,
                      cell: (r) => formatMoney(r.total),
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
