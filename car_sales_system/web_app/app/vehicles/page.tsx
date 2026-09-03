import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Vehicle extends Record<string, unknown> {
  id: number;
  branch?: string;
  stockNo: string;
  name: string;
  make: string;
  model: string;
  year: number;
  priceUSD: number;
  priceUGX: number;
  mileage: number;
  fuelType: string | null;
  transmission: string | null;
  color: string | null;
  status: string;
  isActive: number;
}

export default async function Vehicles() {
  return (
    <Page path="/vehicles" load={(s) => resource<Vehicle>("vehicles", s)}>
      {(rows) => {
        const onSite = rows.filter((r) => Number(r.isActive) === 1);
        const inStock = onSite.filter((r) => String(r.status) === "inStock");
        // Priced in dollars on the desktop and converted per invoice at that
        // invoice's own rate, so the yard's value is a dollar figure. Summing
        // priceUGX would add up conversions made on different days.
        const valueUSD = inStock.reduce((t, r) => t + Number(r.priceUSD ?? 0), 0);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="On the yard" value={formatCount(inStock.length)} />
              <GlassKpiCard
                label="Value in stock"
                value={`US$ ${Math.round(valueUSD).toLocaleString("en-UG")}`}
              />
              <GlassKpiCard
                label="Sold or gone"
                value={formatCount(onSite.length - inStock.length)}
              />
            </GlassGrid>

            <GlassCard
              title="Vehicles"
              note="What the yard is holding. Prices are the dollar figures the
                    desktop keeps; each invoice converts at the rate agreed on
                    the day it was raised."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={onSite}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No vehicles have synced from the office yet."
                  columns={[
                    { key: "stock", header: "Stock no.", cell: (r) => r.stockNo },
                    {
                      key: "vehicle",
                      header: "Vehicle",
                      cell: (r) => `${r.make} ${r.model} ${r.year}`.trim(),
                    },
                    { key: "fuel", header: "Fuel", cell: (r) => r.fuelType || "—" },
                    {
                      key: "gears",
                      header: "Gearbox",
                      cell: (r) => r.transmission || "—",
                    },
                    {
                      key: "km",
                      header: "Mileage",
                      numeric: true,
                      cell: (r) =>
                        Number(r.mileage) > 0
                          ? `${formatCount(r.mileage)} km`
                          : "—",
                    },
                    {
                      key: "status",
                      header: "Status",
                      cell: (r) => (
                        <GlassChip
                          tone={String(r.status) === "inStock" ? "success" : undefined}
                        >
                          {String(r.status) === "inStock" ? "in stock" : String(r.status)}
                        </GlassChip>
                      ),
                    },
                    {
                      key: "usd",
                      header: "Price",
                      numeric: true,
                      cell: (r) =>
                        `US$ ${Math.round(Number(r.priceUSD ?? 0)).toLocaleString("en-UG")}`,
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
