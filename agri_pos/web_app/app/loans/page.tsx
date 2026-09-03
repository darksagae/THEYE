import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Loan extends Record<string, unknown> {
  id: number;
  branch?: string;
  customer_name: string;
  contact: string;
  cash_paid: number;
  balance: number;
  pledged_date: string;
  status: string;
  at: string;
}

export default async function Loans() {
  return (
    <Page path="/loans" load={(s) => resource<Loan>("loans", s)}>
      {(rows) => {
        const open = rows.filter((r) => String(r.status) === "open");
        // Summed over the open loans only, and each balance is already
        // non-negative in the schema. A cleared loan carries a zero balance,
        // so including them would be harmless — and excluding them is what
        // makes the figure answer "who still owes us".
        const owed = open.reduce((t, r) => t + Number(r.balance ?? 0), 0);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Owed on credit" value={formatMoney(owed)} />
              <GlassKpiCard label="Open accounts" value={open.length} />
              <GlassKpiCard label="Cleared" value={rows.length - open.length} />
            </GlassGrid>

            <GlassCard
              title="Loans and credit"
              note="Credit given as part of a sale at the counter. This is not a
                    lending business — every loan here belongs to a receipt."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={rows}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No credit has been given, or nothing has synced yet."
                  columns={[
                    {
                      key: "who",
                      header: "Customer",
                      cell: (r) => r.customer_name,
                    },
                    { key: "contact", header: "Contact", cell: (r) => r.contact || "—" },
                    { key: "at", header: "Taken", cell: (r) => formatWhen(r.at) },
                    {
                      key: "due",
                      header: "Pledged for",
                      cell: (r) => String(r.pledged_date ?? "—"),
                    },
                    {
                      key: "paid",
                      header: "Paid at till",
                      numeric: true,
                      cell: (r) => formatMoney(r.cash_paid),
                    },
                    {
                      key: "balance",
                      header: "Still owed",
                      numeric: true,
                      cell: (r) => formatMoney(r.balance),
                    },
                    {
                      key: "status",
                      header: "Status",
                      cell: (r) => (
                        <GlassChip
                          tone={String(r.status) === "cleared" ? "success" : "warning"}
                        >
                          {String(r.status)}
                        </GlassChip>
                      ),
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
