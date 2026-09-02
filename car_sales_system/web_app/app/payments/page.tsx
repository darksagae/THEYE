import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";
import { paymentMethod, paymentStatus } from "../../lib/codes.ts";

export const dynamic = "force-dynamic";

interface Payment extends Record<string, unknown> {
  id: number;
  branch?: string;
  invoiceId: number;
  amount: number;
  method: number;
  status: number;
  paymentDate: string;
  referenceNumber: string | null;
  reference: string | null;
}

interface Invoice extends Record<string, unknown> {
  id: number;
  branch?: string;
  invoiceNumber: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Payments() {
  return (
    <Page
      path="/payments"
      load={async (s) => ({
        payments: await resource<Payment>("payments", s),
        invoices: await resource<Invoice>("invoices", s).catch(() => []),
      })}
    >
      {({ payments, invoices }) => {
        const invoice = new Map(
          invoices.map((i) => [key(i.branch, i.id), i.invoiceNumber]),
        );
        // Only completed payments are money in. A pending or failed one is a
        // record of an attempt, and counting it would overstate the takings.
        const taken = payments
          .filter((p) => paymentStatus(p.status) === "completed")
          .reduce((t, p) => t + Number(p.amount ?? 0), 0);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Received" value={formatMoney(taken)} />
              <GlassKpiCard label="Payments shown" value={payments.length} />
            </GlassGrid>

            <GlassCard
              title="Payments"
              note="Money in against an invoice. Only completed payments count
                    toward the total — a pending or failed one is a record of an
                    attempt, not of money received."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={payments}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No payments have synced yet."
                  columns={[
                    {
                      key: "at",
                      header: "When",
                      cell: (r) => formatWhen(r.paymentDate),
                    },
                    {
                      key: "invoice",
                      header: "Invoice",
                      cell: (r) =>
                        invoice.get(key(r.branch, r.invoiceId)) ?? `#${r.invoiceId}`,
                    },
                    {
                      key: "method",
                      header: "Paid by",
                      cell: (r) => <GlassChip>{paymentMethod(r.method)}</GlassChip>,
                    },
                    {
                      key: "ref",
                      header: "Reference",
                      cell: (r) =>
                        String(r.referenceNumber || r.reference || "—"),
                    },
                    {
                      key: "status",
                      header: "Status",
                      cell: (r) => {
                        const s = paymentStatus(r.status);
                        return (
                          <GlassChip
                            tone={
                              s === "completed"
                                ? "success"
                                : s === "failed"
                                  ? "error"
                                  : "warning"
                            }
                          >
                            {s}
                          </GlassChip>
                        );
                      },
                    },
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
