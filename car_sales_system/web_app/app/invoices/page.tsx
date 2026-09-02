import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatDay, formatMoney } from "../../lib/product.ts";
import { invoiceStatus, isOutstanding } from "../../lib/codes.ts";

export const dynamic = "force-dynamic";

interface Invoice extends Record<string, unknown> {
  id: number;
  branch?: string;
  invoiceNumber: string;
  invoiceType: string;
  customerId: number;
  stockNo: string | null;
  vehicleMake: string | null;
  vehicleModel: string | null;
  vehicleYear: number | null;
  invoiceDate: string;
  dueDate: string;
  status: number;
  carPriceUSD: number;
  exchangeRate: number;
  firstInstallmentUGX: number;
  secondInstallmentUGX: number;
}

interface Customer extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

const TONE: Record<string, "success" | "warning" | "error" | undefined> = {
  paid: "success",
  overdue: "error",
  cancelled: undefined,
  sent: "warning",
  pending: "warning",
  draft: undefined,
};

/** What an invoice comes to, in shillings, at the rate it was raised at. */
function total(r: Invoice): number {
  return Number(r.firstInstallmentUGX ?? 0) + Number(r.secondInstallmentUGX ?? 0);
}

export default async function Invoices() {
  return (
    <Page
      path="/invoices"
      load={async (s) => ({
        invoices: await resource<Invoice>("invoices", s),
        customers: await resource<Customer>("customers", s).catch(() => []),
      })}
    >
      {({ invoices, customers }) => {
        const customer = new Map(customers.map((c) => [key(c.branch, c.id), c.name]));
        const owing = invoices.filter((r) => isOutstanding(r.status));
        const owed = owing.reduce((t, r) => t + total(r), 0);
        const overdue = invoices.filter(
          (r) => invoiceStatus(r.status) === "overdue",
        );

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Still owed" value={formatMoney(owed)} />
              <GlassKpiCard label="Open invoices" value={formatCount(owing.length)} />
              <GlassKpiCard
                label="Overdue"
                value={formatCount(overdue.length)}
                direction={overdue.length > 0 ? "down" : "up"}
              />
            </GlassGrid>

            <GlassCard
              title="Invoices"
              note="Each total is the two instalments added at the rate agreed on
                    the day the invoice was raised — not today's rate, which is
                    why the figures here match the paper a customer is holding."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={invoices}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No invoices have synced from the office yet."
                  columns={[
                    { key: "no", header: "Invoice", cell: (r) => r.invoiceNumber },
                    {
                      key: "raised",
                      header: "Raised",
                      cell: (r) => formatDay(r.invoiceDate),
                    },
                    {
                      key: "customer",
                      header: "Customer",
                      cell: (r) =>
                        customer.get(key(r.branch, r.customerId)) ??
                        `#${r.customerId}`,
                    },
                    {
                      key: "vehicle",
                      header: "Vehicle",
                      cell: (r) =>
                        [r.vehicleMake, r.vehicleModel, r.vehicleYear]
                          .filter(Boolean)
                          .join(" ") || (r.stockNo ? String(r.stockNo) : "—"),
                    },
                    { key: "due", header: "Due", cell: (r) => formatDay(r.dueDate) },
                    {
                      key: "status",
                      header: "Status",
                      cell: (r) => {
                        const s = invoiceStatus(r.status);
                        return <GlassChip tone={TONE[s]}>{s}</GlassChip>;
                      },
                    },
                    {
                      key: "total",
                      header: "Total",
                      numeric: true,
                      cell: (r) => formatMoney(total(r)),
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
