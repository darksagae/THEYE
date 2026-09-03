import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface MenuItem extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  category: string;
  price: number;
  available: number;
}

export default async function Menu() {
  return (
    <Page path="/menu" load={(s) => resource<MenuItem>("menu", s)}>
      {(rows) => {
        const off = rows.filter((r) => Number(r.available) === 0);
        const categories = new Set(rows.map((r) => String(r.category || "")));
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Dishes" value={formatCount(rows.length)} />
              <GlassKpiCard label="Sections" value={formatCount(categories.size)} />
              <GlassKpiCard
                label="Off the menu"
                value={formatCount(off.length)}
                direction={off.length > 0 ? "down" : "up"}
              />
            </GlassGrid>

            <GlassCard
              title="Menu"
              note="What the kitchen is offering and what it charges. Changed at
                    the terminal, where the prices the tickets use come from."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={rows}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No menu has synced yet."
                  columns={[
                    { key: "name", header: "Dish", cell: (r) => r.name },
                    {
                      key: "cat",
                      header: "Section",
                      cell: (r) => r.category || "—",
                    },
                    {
                      key: "state",
                      header: "On",
                      cell: (r) =>
                        Number(r.available) === 1 ? (
                          <GlassChip tone="success">serving</GlassChip>
                        ) : (
                          <GlassChip tone="warning">off</GlassChip>
                        ),
                    },
                    {
                      key: "price",
                      header: "Price",
                      numeric: true,
                      cell: (r) => formatMoney(r.price),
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
