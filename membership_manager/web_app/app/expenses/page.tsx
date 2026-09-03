import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, RecordExpense, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { MONEY, formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Expense extends Record<string, unknown> {
  id: number;
  branch?: string;
  description: string;
  category: string;
  amount: number;
  operator: string;
  at: string;
}

export default async function Expenses() {
  return (
    <Page path="/expenses" load={(s) => resource<Expense>("expenses", s)}>
      {(rows, who) => {
        const total = rows.reduce((t, r) => t + Number(r.amount ?? 0), 0);
        const byCategory = new Map<string, number>();
        for (const r of rows) {
          const k = String(r.category || "general");
          byCategory.set(k, (byCategory.get(k) ?? 0) + Number(r.amount ?? 0));
        }
        const top = [...byCategory.entries()].sort((a, b) => b[1] - a[1]);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Total shown" value={formatMoney(total)} />
              {top.slice(0, 3).map(([name, amount]) => (
                <GlassKpiCard
                  key={name}
                  label={name}
                  value={formatMoney(amount)}
                />
              ))}
            </GlassGrid>

            <RecordExpense role={who.role} money={MONEY} />

            <GlassCard
              title="Expenses"
              note="Money out, as recorded at the front desk. The most recent 200 —
                    the Books page has the full total."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={rows}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No expenses have synced yet."
                  columns={[
                    { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                    {
                      key: "what",
                      header: "Description",
                      cell: (r) => r.description,
                    },
                    {
                      key: "cat",
                      header: "Category",
                      cell: (r) => r.category || "general",
                    },
                    { key: "who", header: "Recorded by", cell: (r) => r.operator },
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
