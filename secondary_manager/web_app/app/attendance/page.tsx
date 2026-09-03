import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatDay } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Attendance extends Record<string, unknown> {
  id: number;
  branch?: string;
  student_id: number;
  on_date: string;
  status: string;
  operator: string;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  admission_no?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

const TONE: Record<string, "success" | "warning" | "error"> = {
  present: "success",
  late: "warning",
  absent: "error",
};

export default async function Register() {
  return (
    <Page
      path="/attendance"
      load={async (s) => ({
        rows: await resource<Attendance>("attendance", s),
        students: await resource<Named>("students", s),
      })}
    >
      {({ rows, students }) => {
        const pupil = new Map(students.map((s) => [key(s.branch, s.id), s]));
        // Newest first. The register syncs in insertion order, which is by
        // pupil within a day, so an unsorted list opens on whichever child
        // happens to be first in the roll rather than on today.
        const recent = [...rows].sort((a, b) =>
          String(b.on_date).localeCompare(String(a.on_date)),
        );
        const days = new Set(rows.map((r) => String(r.on_date))).size;
        const counts = { present: 0, late: 0, absent: 0 } as Record<string, number>;
        for (const r of rows) {
          const s = String(r.status);
          if (s in counts) counts[s] += 1;
        }
        const marked = rows.length;

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Days marked" value={formatCount(days)} />
              <GlassKpiCard
                label="Present"
                // A rate needs a denominator. With nothing marked there is no
                // attendance rate, and "0%" would say the school is empty.
                value={
                  marked > 0
                    ? `${((counts.present / marked) * 100).toFixed(1)}%`
                    : "—"
                }
              />
              <GlassKpiCard label="Late" value={formatCount(counts.late)} />
              <GlassKpiCard label="Absent" value={formatCount(counts.absent)} />
            </GlassGrid>

            <GlassCard
              title="Attendance"
              note="The register as the office marked it, most recent day first.
                    This is a copy — a register marked here and one marked at
                    the office would be two answers to one question."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={recent}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No register has synced yet."
                  columns={[
                    {
                      key: "day",
                      header: "Day",
                      cell: (r) => formatDay(r.on_date),
                    },
                    {
                      key: "pupil",
                      header: "Pupil",
                      cell: (r) => {
                        const s = pupil.get(key(r.branch, r.student_id));
                        return s
                          ? `${s.name} (${s.admission_no ?? ""})`.trim()
                          : `#${r.student_id}`;
                      },
                    },
                    {
                      key: "status",
                      header: "Marked",
                      cell: (r) => (
                        <GlassChip tone={TONE[String(r.status)]}>
                          {String(r.status)}
                        </GlassChip>
                      ),
                    },
                    { key: "who", header: "Marked by", cell: (r) => r.operator },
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
