import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, books } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

export default async function Books() {
  return (
    <Page path="/books" load={(s) => books(s)}>
      {(b) => (
        <>
          <GlassGrid>
            <GlassKpiCard label="Revenue" value={formatMoney(b.revenue)} />
            <GlassKpiCard label="Cost of sales" value={formatMoney(b.costOfSales)} />
            <GlassKpiCard label="Expenses" value={formatMoney(b.expenses)} />
            <GlassKpiCard
              label="Gross profit"
              value={formatMoney(b.revenue - b.costOfSales)}
            />
            <GlassKpiCard label="VAT collected" value={formatMoney(b.vatCollected)} />
            <GlassKpiCard label="Owed to us" value={formatMoney(b.receivables)} />
            <GlassKpiCard label="Cash and mobile" value={formatMoney(b.cash)} />
          </GlassGrid>

          <GlassCard
            title="Trial balance"
            note="Computed from the same double-entry journal the terminal posts,
                  so these figures agree with the Books screen there by
                  construction rather than by coincidence."
          >
            <div style={{ marginTop: 16 }}>
              <GlassTable
                rows={b.trialBalance}
                rowKey={(r) => r.code}
                empty="No entries have synced yet."
                columns={[
                  { key: "code", header: "Code", cell: (r) => r.code },
                  { key: "name", header: "Account", cell: (r) => r.name },
                  { key: "kind", header: "Kind", cell: (r) => r.kind },
                  {
                    key: "debit",
                    header: "Debit",
                    numeric: true,
                    cell: (r) => formatMoney(r.debit),
                  },
                  {
                    key: "credit",
                    header: "Credit",
                    numeric: true,
                    cell: (r) => formatMoney(r.credit),
                  },
                  {
                    key: "balance",
                    header: "Balance",
                    numeric: true,
                    cell: (r) => formatMoney(r.balance),
                  },
                ]}
              />
            </div>
          </GlassCard>
        </>
      )}
    </Page>
  );
}
