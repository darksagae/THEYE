/**
 * The one table this product has, drawn three times.
 *
 * Offloading, Onloading and All trucks differ only in which rows they ask the
 * portal for, so the columns live here rather than in three files that would
 * drift apart the first time somebody added a column to one of them.
 */

import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";
import type { PortalSession } from "@theye/web-core";

import { formatCount, formatKg, formatMoney, formatWhen } from "./product.ts";

export interface Truck extends Record<string, unknown> {
  id: number;
  branch?: string;
  kind: string;
  truck_plate: string;
  seller: string;
  buyer: string;
  commodity: string;
  buying_price_per_kg: number;
  operator: string;
  started_at: string;
  registered_at: string | null;
  status: string;
}

export interface Bag extends Record<string, unknown> {
  branch?: string;
  truck_id: number;
  position: number;
  kg: number;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export async function loadTrucks(session: PortalSession, which: string) {
  return {
    trucks: await resource<Truck>(which, session),
    bags: await resource<Bag>("bag-weights", session).catch(() => []),
  };
}

export function TruckTable({
  trucks,
  bags,
  title,
  note,
}: {
  trucks: Truck[];
  bags: Bag[];
  title: string;
  note: string;
}) {
  const weighed = new Map<string, { kg: number; bags: number }>();
  for (const b of bags) {
    const k = key(b.branch, b.truck_id);
    const held = weighed.get(k) ?? { kg: 0, bags: 0 };
    held.kg += Number(b.kg ?? 0);
    held.bags += 1;
    weighed.set(k, held);
  }

  const totalKg = trucks.reduce(
    (t, r) => t + (weighed.get(key(r.branch, r.id))?.kg ?? 0),
    0,
  );
  // Value is the weight times the price agreed on that truck, summed per
  // truck. A single average price across the yard would be wrong the moment
  // two lorries brought different commodities.
  const value = trucks.reduce(
    (t, r) =>
      t +
      (weighed.get(key(r.branch, r.id))?.kg ?? 0) *
        Number(r.buying_price_per_kg ?? 0),
    0,
  );
  const open = trucks.filter((r) => String(r.status) === "open");

  return (
    <>
      <GlassGrid>
        <GlassKpiCard label="Trucks" value={formatCount(trucks.length)} />
        <GlassKpiCard
          label="Still open"
          value={formatCount(open.length)}
          direction={open.length > 0 ? "down" : "up"}
        />
        <GlassKpiCard label="Weighed" value={formatKg(totalKg)} />
        <GlassKpiCard label="At the agreed price" value={formatMoney(value)} />
      </GlassGrid>

      <GlassCard title={title} note={note}>
        <div style={{ marginTop: 16 }}>
          <GlassTable
            rows={trucks}
            rowKey={(r) => key(r.branch, r.id)}
            empty="No trucks have synced from the yard yet."
            columns={[
              { key: "plate", header: "Plate", cell: (r) => r.truck_plate },
              {
                key: "started",
                header: "Arrived",
                cell: (r) => formatWhen(r.started_at),
              },
              { key: "seller", header: "Seller", cell: (r) => r.seller || "—" },
              { key: "buyer", header: "Buyer", cell: (r) => r.buyer || "—" },
              {
                key: "commodity",
                header: "Commodity",
                cell: (r) =>
                  r.commodity ? <GlassChip>{String(r.commodity)}</GlassChip> : "—",
              },
              {
                key: "bags",
                header: "Bags",
                numeric: true,
                cell: (r) =>
                  formatCount(weighed.get(key(r.branch, r.id))?.bags ?? 0),
              },
              {
                key: "kg",
                header: "Weight",
                numeric: true,
                cell: (r) => formatKg(weighed.get(key(r.branch, r.id))?.kg ?? 0),
              },
              {
                key: "price",
                header: "Per kg",
                numeric: true,
                cell: (r) =>
                  Number(r.buying_price_per_kg) > 0
                    ? formatMoney(r.buying_price_per_kg)
                    : "—",
              },
              {
                key: "status",
                header: "Status",
                cell: (r) =>
                  String(r.status) === "registered" ? (
                    <GlassChip tone="success">registered</GlassChip>
                  ) : (
                    <GlassChip tone="warning">open</GlassChip>
                  ),
              },
            ]}
          />
        </div>
      </GlassCard>
    </>
  );
}
