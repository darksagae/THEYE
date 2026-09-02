import { GlassCard, GlassChip, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen, minutesOpen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Order extends Record<string, unknown> {
  id: number;
  branch?: string;
  ticket_no: string;
  table_id: number | null;
  kind: string;
  status: string;
  opened_at: string;
  closed_at: string | null;
  operator: string;
}

interface Item extends Record<string, unknown> {
  branch?: string;
  order_id: number;
  name: string;
  quantity: number;
  unit_price: number;
}

interface Payment extends Record<string, unknown> {
  branch?: string;
  order_id: number;
  amount: number;
}

interface Table extends Record<string, unknown> {
  id: number;
  branch?: string;
  label: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

const TONE: Record<string, "success" | "warning" | "error" | undefined> = {
  paid: "success",
  void: "error",
  open: "warning",
  sent: "warning",
  ready: "warning",
  served: undefined,
};

export default async function Orders() {
  return (
    <Page
      path="/orders"
      load={async (s) => ({
        orders: await resource<Order>("orders", s),
        items: await resource<Item>("order-items", s),
        payments: await resource<Payment>("order-payments", s),
        tables: await resource<Table>("dining-tables", s).catch(() => []),
      })}
    >
      {({ orders, items, payments, tables }) => {
        const table = new Map(tables.map((t) => [key(t.branch, t.id), t.label]));

        const lines = new Map<string, Item[]>();
        for (const i of items) {
          const k = key(i.branch, i.order_id);
          const held = lines.get(k);
          if (held) held.push(i);
          else lines.set(k, [i]);
        }
        const paid = new Map<string, number>();
        for (const p of payments) {
          const k = key(p.branch, p.order_id);
          paid.set(k, (paid.get(k) ?? 0) + Number(p.amount ?? 0));
        }

        return (
          <GlassCard
            title="Orders"
            note="Every ticket the terminal has opened, newest first. The total
                  is what was actually tendered, not what the lines add up to —
                  a discount or a comped dish makes those two different, and
                  the tendered figure is the one the books agree with."
          >
            <div style={{ marginTop: 16 }}>
              <GlassTable
                rows={orders}
                rowKey={(r) => key(r.branch, r.id)}
                empty="No orders have synced yet."
                columns={[
                  { key: "ticket", header: "Ticket", cell: (r) => r.ticket_no },
                  {
                    key: "opened",
                    header: "Opened",
                    cell: (r) => formatWhen(r.opened_at),
                  },
                  {
                    key: "where",
                    header: "Where",
                    cell: (r) =>
                      r.table_id === null
                        ? String(r.kind).replace("_", " ")
                        : (table.get(key(r.branch, r.table_id)) ?? `#${r.table_id}`),
                  },
                  {
                    key: "lines",
                    header: "Items",
                    cell: (r) => {
                      const l = lines.get(key(r.branch, r.id)) ?? [];
                      return l.length === 0
                        ? "—"
                        : l.map((i) => `${i.name} × ${i.quantity}`).join(", ");
                    },
                  },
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
                    key: "open",
                    header: "Open for",
                    numeric: true,
                    cell: (r) => {
                      const m = minutesOpen(r.opened_at, r.closed_at);
                      return m === null ? "still open" : `${m} min`;
                    },
                  },
                  {
                    key: "total",
                    header: "Tendered",
                    numeric: true,
                    cell: (r) => {
                      const t = paid.get(key(r.branch, r.id));
                      return t === undefined ? "—" : formatMoney(t);
                    },
                  },
                ]}
              />
            </div>
          </GlassCard>
        );
      }}
    </Page>
  );
}
