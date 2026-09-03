import { GlassCard, GlassChip, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Product extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  category: string;
  retail_price: number;
  stock_count: number;
  low_stock_threshold: number;
  expiry_date: string | null;
  batch_no: string;
  supplier: string;
  active: number;
}

/** Within thirty days, or already gone. A pharmacy cannot sell either. */
function expiryTone(raw: unknown): "error" | "warning" | undefined {
  const s = String(raw ?? "");
  if (!s) return undefined;
  const d = new Date(s);
  if (Number.isNaN(d.getTime())) return undefined;
  const days = (d.getTime() - Date.now()) / 86_400_000;
  if (days < 0) return "error";
  if (days <= 30) return "warning";
  return undefined;
}

export default async function Inventory() {
  return (
    <Page path="/inventory" load={(s) => resource<Product>("inventory", s)}>
      {(rows) => {
        const stocked = rows.filter((r) => Number(r.active) === 1);
        return (
          <GlassCard
            title="Inventory"
            note="What the counter last reported holding. Stock moves as the
                  counter sells, so this is a photograph rather than a live
                  count."
          >
            <div style={{ marginTop: 16 }}>
              <GlassTable
                rows={stocked}
                rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                empty="No stock has synced from the counter yet."
                columns={[
                  { key: "name", header: "Item", cell: (r) => r.name },
                  { key: "cat", header: "Category", cell: (r) => r.category || "—" },
                  { key: "batch", header: "Batch", cell: (r) => r.batch_no || "—" },
                  {
                    key: "expiry",
                    header: "Expires",
                    cell: (r) => {
                      const tone = expiryTone(r.expiry_date);
                      if (!r.expiry_date) return "—";
                      return tone ? (
                        <GlassChip tone={tone}>
                          {String(r.expiry_date)}
                        </GlassChip>
                      ) : (
                        String(r.expiry_date)
                      );
                    },
                  },
                  {
                    key: "stock",
                    header: "In stock",
                    numeric: true,
                    cell: (r) => {
                      const low =
                        Number(r.stock_count) <= Number(r.low_stock_threshold);
                      return low ? (
                        <GlassChip tone="warning">
                          {formatCount(r.stock_count)}
                        </GlassChip>
                      ) : (
                        formatCount(r.stock_count)
                      );
                    },
                  },
                  {
                    key: "price",
                    header: "Retail",
                    numeric: true,
                    cell: (r) => formatMoney(r.retail_price),
                  },
                  {
                    key: "supplier",
                    header: "Supplier",
                    cell: (r) => r.supplier || "—",
                  },
                ]}
              />
            </div>
          </GlassCard>
        );
      }}
    </Page>
  );
}
