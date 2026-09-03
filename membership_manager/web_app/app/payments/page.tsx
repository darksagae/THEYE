import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Payment extends Record<string, unknown> {
  id: number;
  branch?: string;
  member_id: number;
  receipt_no: string;
  amount: number;
  operator: string;
  at: string;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  member_no?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Payments() {
  return (
    <Page
      path="/payments"
      load={async (s) => ({
        payments: await resource<Payment>("payments", s),
        members: await resource<Named>("members", s),
      })}
    >
      {({ payments, members }) => {
        const member = new Map(members.map((m) => [key(m.branch, m.id), m]));
        const total = payments.reduce((t, p) => t + Number(p.amount ?? 0), 0);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Shown here" value={formatMoney(total)} />
              <GlassKpiCard label="Receipts" value={payments.length} />
            </GlassGrid>

            <GlassCard
              title="Payments"
              note="Money taken at the front desk, newest first. The most recent
                    200 — the Books page has the full total."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={payments}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No payments have synced yet."
                  columns={[
                    { key: "receipt", header: "Receipt", cell: (r) => r.receipt_no },
                    { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                    {
                      key: "member",
                      header: "Member",
                      cell: (r) => {
                        const m = member.get(key(r.branch, r.member_id));
                        return m
                          ? `${m.name}${m.member_no ? ` (${m.member_no})` : ""}`
                          : `#${r.member_id}`;
                      },
                    },
                    { key: "who", header: "Taken by", cell: (r) => r.operator },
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
