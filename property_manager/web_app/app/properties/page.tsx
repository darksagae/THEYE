import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Property extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  address: string;
  owner_name: string;
  management_fee_percent: number;
}

interface Unit extends Record<string, unknown> {
  id: number;
  branch?: string;
  property_id: number;
  label: string;
  rent: number;
}

interface Lease extends Record<string, unknown> {
  branch?: string;
  unit_id: number;
  active: number;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Properties() {
  return (
    <Page
      path="/properties"
      load={async (s) => ({
        properties: await resource<Property>("properties", s),
        units: await resource<Unit>("units", s),
        leases: await resource<Lease>("leases", s),
      })}
    >
      {({ properties, units, leases }) => {
        const occupied = new Set(
          leases
            .filter((l) => Number(l.active) === 1)
            .map((l) => key(l.branch, l.unit_id)),
        );
        const empty = units.filter((u) => !occupied.has(key(u.branch, u.id)));
        // Rent lost to empty units, which is the number a landlord acts on —
        // an occupancy percentage tells them how they are doing, not what it
        // is costing.
        const voidRent = empty.reduce((t, u) => t + Number(u.rent ?? 0), 0);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Buildings" value={formatCount(properties.length)} />
              <GlassKpiCard label="Units" value={formatCount(units.length)} />
              <GlassKpiCard label="Empty" value={formatCount(empty.length)} />
              <GlassKpiCard
                label="Rent lost to empties"
                value={formatMoney(voidRent)}
                direction={voidRent > 0 ? "down" : "up"}
              />
            </GlassGrid>

            <GlassCard title="Units" note="Every unit, and whether anybody is in it.">
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={units}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No units have synced yet."
                  columns={[
                    {
                      key: "building",
                      header: "Building",
                      cell: (r) =>
                        properties.find(
                          (p) => key(p.branch, p.id) === key(r.branch, r.property_id),
                        )?.name ?? `#${r.property_id}`,
                    },
                    { key: "unit", header: "Unit", cell: (r) => r.label },
                    {
                      key: "state",
                      header: "State",
                      cell: (r) =>
                        occupied.has(key(r.branch, r.id)) ? (
                          <GlassChip tone="success">let</GlassChip>
                        ) : (
                          <GlassChip tone="warning">empty</GlassChip>
                        ),
                    },
                    {
                      key: "rent",
                      header: "Rent",
                      numeric: true,
                      cell: (r) => formatMoney(r.rent),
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
