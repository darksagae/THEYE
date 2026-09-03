import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Move extends Record<string, unknown> {
  id: number;
  branch?: string;
  product_id: number;
  flow: string;
  volume: number;
  unit_cost: number;
  operator: string;
  reason: string;
  at: string;
}

interface Product extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * Why the stock count is what it is.
 *
 * The Inventory page says how much is on the shelf; this says how it got
 * there. A count that looks wrong is answered here or nowhere — the counter
 * writes a reason with every move for exactly this moment.
 */
export default async function StockMoves() {
  return (
    <Page
      path="/stock"
      load={async (s) => ({
        moves: await resource<Move>("stock-moves", s),
        products: await resource<Product>("inventory", s),
      })}
    >
      {({ moves, products }) => {
        const name = new Map(products.map((p) => [key(p.branch, p.id), p.name]));
        const inn = moves.filter((m) => String(m.flow) === "in");
        const out = moves.filter((m) => String(m.flow) === "out");
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Moves shown" value={formatCount(moves.length)} />
              <GlassKpiCard label="Received" value={formatCount(inn.length)} />
              <GlassKpiCard label="Taken out" value={formatCount(out.length)} />
            </GlassGrid>

            <GlassCard
              title="Stock moves"
              note="Every addition and removal, with the reason the counter gave
                    for it. This is where a stock count that looks wrong gets
                    answered."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={moves}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No stock moves have synced yet."
                  columns={[
                    { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                    {
                      key: "item",
                      header: "Item",
                      cell: (r) =>
                        name.get(key(r.branch, r.product_id)) ?? `#${r.product_id}`,
                    },
                    {
                      key: "flow",
                      header: "Direction",
                      cell: (r) => (
                        <GlassChip
                          tone={String(r.flow) === "in" ? "success" : "warning"}
                        >
                          {String(r.flow) === "in" ? "received" : "taken out"}
                        </GlassChip>
                      ),
                    },
                    {
                      key: "qty",
                      header: "Quantity",
                      numeric: true,
                      cell: (r) => formatCount(r.volume),
                    },
                    {
                      key: "cost",
                      header: "Unit cost",
                      numeric: true,
                      cell: (r) =>
                        Number(r.unit_cost) > 0 ? formatMoney(r.unit_cost) : "—",
                    },
                    { key: "who", header: "By", cell: (r) => r.operator },
                    { key: "why", header: "Reason", cell: (r) => r.reason || "—" },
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
