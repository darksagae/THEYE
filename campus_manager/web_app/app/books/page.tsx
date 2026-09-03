import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, books } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

/**
 * Cost of sales and VAT are deliberately not on this page.
 *
 * Both accounts exist — every product gets the same chart from
 * `PosCoreSchema` — and both read zero for a school, which is true and
 * useless. A tile saying "VAT collected: nought" invites somebody to wonder
 * whether the school should have been collecting some. The trial balance
 * below still lists every account, so nothing is hidden, only unfeatured.
 */
export default async function Books() {
  return (
    <Page path="/books" load={(s) => books(s)}>
      {(b) => (
        <>
          <GlassGrid>
            <GlassKpiCard label="Fees received" value={formatMoney(b.revenue)} />
            <GlassKpiCard label="Expenses" value={formatMoney(b.expenses)} />
            <GlassKpiCard
              label="Surplus"
              value={formatMoney(b.revenue - b.expenses)}
            />
            <GlassKpiCard label="Owed to the school" value={formatMoney(b.receivables)} />
            <GlassKpiCard label="Cash and mobile" value={formatMoney(b.cash)} />
          </GlassGrid>

          <GlassCard
            title="Trial balance"
            note="Computed from the same double-entry journal the registry posts
                  when a fee is received, so these figures agree with the
                  Books screen there by construction rather than by
                  coincidence."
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
