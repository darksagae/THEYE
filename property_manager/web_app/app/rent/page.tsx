import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Payment extends Record<string, unknown> {
  id: number;
  branch?: string;
  lease_id: number;
  receipt_no: string;
  amount: number;
  operator: string;
  at: string;
}

interface Lease extends Record<string, unknown> {
  id: number;
  branch?: string;
  unit_id: number;
  tenant_id: number;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name?: string;
  label?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function RentDesk() {
  return (
    <Page
      path="/rent"
      load={async (s) => ({
        payments: await resource<Payment>("rent", s),
        leases: await resource<Lease>("leases", s),
        tenants: await resource<Named>("tenants", s),
        units: await resource<Named>("units", s),
      })}
    >
      {({ payments, leases, tenants, units }) => {
        const lease = new Map(leases.map((l) => [key(l.branch, l.id), l]));
        const tenant = new Map(tenants.map((t) => [key(t.branch, t.id), t.name]));
        const unit = new Map(units.map((u) => [key(u.branch, u.id), u.label]));
        const total = payments.reduce((t, p) => t + Number(p.amount ?? 0), 0);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Shown here" value={formatMoney(total)} />
              <GlassKpiCard label="Receipts" value={payments.length} />
            </GlassGrid>

            <GlassCard
              title="Rent desk"
              note="Rent received at the office, newest first. The most recent
                    200 — the Arrears page has the position for every lease."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={payments}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No rent payments have synced yet."
                  columns={[
                    { key: "receipt", header: "Receipt", cell: (r) => r.receipt_no },
                    { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                    {
                      key: "tenant",
                      header: "Tenant",
                      cell: (r) => {
                        const l = lease.get(key(r.branch, r.lease_id));
                        return l
                          ? (tenant.get(key(l.branch, l.tenant_id)) ?? `#${l.tenant_id}`)
                          : `lease #${r.lease_id}`;
                      },
                    },
                    {
                      key: "unit",
                      header: "Unit",
                      cell: (r) => {
                        const l = lease.get(key(r.branch, r.lease_id));
                        return l
                          ? (unit.get(key(l.branch, l.unit_id)) ?? `#${l.unit_id}`)
                          : "—";
                      },
                    },
                    { key: "who", header: "Received by", cell: (r) => r.operator },
                    {
                      key: "amount",
                      header: "Amount",
                      numeric: true,
                      cell: (r) => formatMoney(r.amount),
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
