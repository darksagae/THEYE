import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatMoney, formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Payment extends Record<string, unknown> {
  id: number;
  branch?: string;
  student_id: number;
  receipt_no: string;
  amount: number;
  method: string;
  semester_id: number | null;
  operator: string;
  at: string;
}

interface Student extends Record<string, unknown> {
  id: number;
  branch?: string;
  admission_no?: string;
  registration_no?: string;
  name?: string;
}

export default async function FeeDesk() {
  return (
    <Page
      path="/fees"
      load={async (s) => ({
        payments: await resource<Payment>("fees", s),
        students: await resource<Student>("students", s),
        semesters: await resource<Student>("semesters", s).catch(() => []),
      })}
    >
      {({ payments, students, semesters }) => {
        // Keyed on (branch, id) because CloudSync keys mirrored rows that way:
        // a school syncing from two campuses holds two pupils numbered 7, and
        // a receipt filed against the wrong one still adds up.
        const byId = new Map(
          students.map((s) => [`${s.branch ?? ""}::${s.id}`, s]),
        );
        // Campus keys a payment to a semester row, not to a term's name.
        const semester = new Map(
          semesters.map((t) => [`${t.branch ?? ""}::${t.id}`, t.name]),
        );
        const total = payments.reduce((t, p) => t + Number(p.amount ?? 0), 0);
        const byMethod = new Map<string, number>();
        for (const p of payments) {
          const k = String(p.method || "cash");
          byMethod.set(k, (byMethod.get(k) ?? 0) + Number(p.amount ?? 0));
        }

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Shown here" value={formatMoney(total)} />
              {[...byMethod.entries()].map(([method, amount]) => (
                <GlassKpiCard
                  key={method}
                  label={`By ${method}`}
                  value={formatMoney(amount)}
                />
              ))}
            </GlassGrid>

            <GlassCard
              title="Fees desk"
              note="Fees received at the registry, newest first. The most recent 300."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={payments}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No fee payments have synced yet."
                  columns={[
                    {
                      key: "receipt",
                      header: "Receipt",
                      cell: (r) => r.receipt_no,
                    },
                    { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                    {
                      key: "pupil",
                      header: "Pupil",
                      cell: (r) => {
                        const s = byId.get(
                          `${r.branch ?? ""}::${r.student_id}`,
                        );
                        // The admission number, not the row id: it is what the
                        // receipt in the parent's hand says.
                        return s
                          ? `${s.name} (${s.registration_no ?? s.admission_no ?? s.id})`
                          : `#${r.student_id}`;
                      },
                    },
                    {
                      key: "semester",
                      header: "Semester",
                      cell: (r) =>
                        r.semester_id == null
                          ? "—"
                          : (semester.get(`${r.branch ?? ""}::${r.semester_id}`) ??
                            `#${r.semester_id}`),
                    },
                    {
                      key: "method",
                      header: "Paid by",
                      cell: (r) => <GlassChip>{String(r.method)}</GlassChip>,
                    },
                    {
                      key: "who",
                      header: "Received by",
                      cell: (r) => r.operator,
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
