import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Charge extends Record<string, unknown> {
  id: number;
  branch?: string;
  lease_id: number;
  period: string;
  amount: number;
  raised_at: string;
}

interface Payment extends Record<string, unknown> {
  id: number;
  branch?: string;
  lease_id: number;
  amount: number;
}

interface Lease extends Record<string, unknown> {
  id: number;
  branch?: string;
  unit_id: number;
  tenant_id: number;
  active: number;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name?: string;
  label?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * The rent roll: who is behind, and by how much.
 *
 * Charged less paid, per lease, floored at nought. A tenant who has paid three
 * months ahead must not cancel out another tenant's arrears and tell a
 * landlord the building is square — the same floor the school's fees needed,
 * and the same one membership's Renewals was missing.
 *
 * Computed here rather than at the portal because, unlike the school's, this
 * one is a sum over two flat lists rather than a three-table join: the number
 * of leases a company has is small, and asking for a bespoke portal report
 * would buy nothing.
 */
export default async function Arrears() {
  return (
    <Page
      path="/arrears"
      load={async (s) => ({
        charges: await resource<Charge>("charges", s),
        payments: await resource<Payment>("rent", s),
        leases: await resource<Lease>("leases", s),
        tenants: await resource<Named>("tenants", s),
        units: await resource<Named>("units", s),
      })}
    >
      {({ charges, payments, leases, tenants, units }) => {
        const tenant = new Map(tenants.map((t) => [key(t.branch, t.id), t.name]));
        const unit = new Map(units.map((u) => [key(u.branch, u.id), u.label]));

        const charged = new Map<string, number>();
        for (const c of charges) {
          const k = key(c.branch, c.lease_id);
          charged.set(k, (charged.get(k) ?? 0) + Number(c.amount ?? 0));
        }
        const paid = new Map<string, number>();
        for (const p of payments) {
          const k = key(p.branch, p.lease_id);
          paid.set(k, (paid.get(k) ?? 0) + Number(p.amount ?? 0));
        }

        const rows = leases
          .filter((l) => Number(l.active) === 1)
          .map((l) => {
            const k = key(l.branch, l.id);
            const due = charged.get(k) ?? 0;
            const got = paid.get(k) ?? 0;
            return {
              id: k,
              tenant: tenant.get(key(l.branch, l.tenant_id)) ?? `#${l.tenant_id}`,
              unit: unit.get(key(l.branch, l.unit_id)) ?? `#${l.unit_id}`,
              charged: due,
              paid: got,
              // The floor is per tenant, not on the total.
              owed: Math.max(due - got, 0),
            };
          })
          .sort((a, b) => b.owed - a.owed);

        const behind = rows.filter((r) => r.owed > 0);
        const total = behind.reduce((t, r) => t + r.owed, 0);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Rent outstanding" value={formatMoney(total)} />
              <GlassKpiCard label="Tenants behind" value={formatCount(behind.length)} />
              <GlassKpiCard
                label="Square"
                value={formatCount(rows.length - behind.length)}
              />
            </GlassGrid>

            <GlassCard
              title="Arrears"
              note="Rent charged against a sitting lease, less what has been
                    paid. A tenant who has paid ahead reads as nought rather
                    than as a credit — one tenant paying early must not cancel
                    out another's debt in the total."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={behind}
                  rowKey={(r) => r.id}
                  empty="Every sitting tenant is square, or nothing has synced yet."
                  columns={[
                    { key: "tenant", header: "Tenant", cell: (r) => r.tenant },
                    {
                      key: "unit",
                      header: "Unit",
                      cell: (r) => <GlassChip>{String(r.unit)}</GlassChip>,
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
