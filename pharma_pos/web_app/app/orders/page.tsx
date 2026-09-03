import { GlassCard, GlassChip, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface PurchaseOrder extends Record<string, unknown> {
  id: number;
  branch?: string;
  po_no: string;
  supplier: string;
  at: string;
  operator: string;
  status: string;
  total_cost: number;
}

const TONE: Record<string, "success" | "warning" | undefined> = {
  received: "success",
  sent: "warning",
  draft: undefined,
};

export default async function PurchaseOrders() {
  return (
    <Page
      path="/orders"
      load={(s) => resource<PurchaseOrder>("purchase-orders", s)}
    >
      {(rows) => (
        <GlassCard
          title="Purchase orders"
          note="What has been ordered from suppliers, and what has arrived."
        >
          <div style={{ marginTop: 16 }}>
            <GlassTable
              rows={rows}
              rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
              empty="No purchase orders have synced yet."
              columns={[
                { key: "po", header: "Order", cell: (r) => r.po_no },
                { key: "at", header: "Raised", cell: (r) => formatWhen(r.at) },
                {
                  key: "supplier",
                  header: "Supplier",
                  cell: (r) => r.supplier || "—",
                },
                { key: "who", header: "Raised by", cell: (r) => r.operator },
                {
                  key: "status",
                  header: "Status",
                  cell: (r) => (
                    <GlassChip tone={TONE[String(r.status)]}>
                      {String(r.status)}
                    </GlassChip>
                  ),
                },
                {
                  key: "cost",
                  header: "Cost",
                  numeric: true,
                  cell: (r) => formatMoney(r.total_cost),
                },
              ]}
            />
          </div>
        </GlassCard>
      )}
    </Page>
  );
}
