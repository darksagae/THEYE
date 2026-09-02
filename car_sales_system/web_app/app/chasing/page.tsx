import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatDay, formatMoney } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Letter extends Record<string, unknown> {
  id: number;
  branch?: string;
  invoiceId: number;
  letterNumber: string;
  issueDate: string;
  amount: number;
  daysOverdue: number;
  status: string;
  subject: string;
}

interface Reminder extends Record<string, unknown> {
  id: number;
  branch?: string;
  invoice_id: number;
  reminder_number: string;
  type: string;
  status: string;
  scheduled_date: string;
  sent_date: string | null;
  subject: string;
}

interface Invoice extends Record<string, unknown> {
  id: number;
  branch?: string;
  invoiceNumber: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * Who has been chased, and how hard.
 *
 * Two tables, and they do not agree with each other on naming: `demand_letters`
 * is camelCase (`invoiceId`) and `payment_reminders` is snake_case
 * (`invoice_id`), in the same product. Both are read as they are rather than
 * normalised, because the sync mirrors columns verbatim and inventing a
 * consistency the database does not have would only move the surprise.
 */
export default async function Chasing() {
  return (
    <Page
      path="/chasing"
      load={async (s) => ({
        letters: await resource<Letter>("demand-letters", s),
        reminders: await resource<Reminder>("reminders", s).catch(() => []),
        invoices: await resource<Invoice>("invoices", s).catch(() => []),
      })}
    >
      {({ letters, reminders, invoices }) => {
        const invoice = new Map(
          invoices.map((i) => [key(i.branch, i.id), i.invoiceNumber]),
        );
        const chased = letters.reduce((t, l) => t + Number(l.amount ?? 0), 0);
        const worst = letters.reduce(
          (m, l) => Math.max(m, Number(l.daysOverdue ?? 0)),
          0,
        );

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Letters sent" value={formatCount(letters.length)} />
              <GlassKpiCard label="Chased for" value={formatMoney(chased)} />
              <GlassKpiCard
                label="Longest overdue"
                // Nought days on no letters is not "nothing is overdue" — it
                // is "nobody has been chased", which is a different fact.
                value={letters.length === 0 ? "—" : `${worst} days`}
                direction={worst > 0 ? "down" : "up"}
              />
              <GlassKpiCard label="Reminders" value={formatCount(reminders.length)} />
            </GlassGrid>

            <GlassCard title="Demand letters" note="What has been formally sent.">
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={letters}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="Nobody has been sent a demand letter."
                  columns={[
                    { key: "no", header: "Letter", cell: (r) => r.letterNumber },
                    {
                      key: "issued",
                      header: "Issued",
                      cell: (r) => formatDay(r.issueDate),
                    },
                    {
                      key: "invoice",
                      header: "Invoice",
                      cell: (r) =>
                        invoice.get(key(r.branch, r.invoiceId)) ?? `#${r.invoiceId}`,
                    },
                    {
                      key: "late",
                      header: "Overdue",
                      numeric: true,
                      cell: (r) => `${r.daysOverdue} days`,
                    },
                    {
                      key: "status",
                      header: "Status",
                      cell: (r) => <GlassChip>{String(r.status)}</GlassChip>,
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

            <GlassCard
              title="Reminders"
              note="The softer chase — scheduled, and sent when its day comes."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={reminders}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No reminders are scheduled."
                  columns={[
                    { key: "no", header: "Reminder", cell: (r) => r.reminder_number },
                    { key: "kind", header: "Kind", cell: (r) => r.type },
                    {
                      key: "invoice",
                      header: "Invoice",
                      cell: (r) =>
                        invoice.get(key(r.branch, r.invoice_id)) ??
                        `#${r.invoice_id}`,
                    },
                    {
                      key: "due",
                      header: "Scheduled",
                      cell: (r) => formatDay(r.scheduled_date),
                    },
                    {
                      key: "sent",
                      header: "Sent",
                      cell: (r) =>
                        r.sent_date ? (
                          formatDay(r.sent_date)
                        ) : (
                          <GlassChip tone="warning">not yet</GlassChip>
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
