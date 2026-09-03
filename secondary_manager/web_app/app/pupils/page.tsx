import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatDay } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Student extends Record<string, unknown> {
  id: number;
  branch?: string;
  admission_no: string;
  name: string;
  class_id: number | null;
  gender: string;
  date_of_birth: string;
  guardian_name: string;
  guardian_phone: string;
  active: number;
}

interface Klass extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
}

export default async function Pupils() {
  return (
    <Page
      path="/pupils"
      load={async (s) => ({
        students: await resource<Student>("students", s),
        classes: await resource<Klass>("classes", s),
      })}
    >
      {({ students, classes }) => {
        const className = new Map(
          classes.map((c) => [`${c.branch ?? ""}::${c.id}`, c.name]),
        );
        const onRoll = students.filter((s) => Number(s.active) === 1);
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="On roll" value={formatCount(onRoll.length)} />
              <GlassKpiCard label="Classes" value={formatCount(classes.length)} />
              <GlassKpiCard
                label="Left the school"
                value={formatCount(students.length - onRoll.length)}
              />
            </GlassGrid>

            <GlassCard
              title="Pupils"
              note="Everyone currently on the roll. A pupil who has left is
                    counted above but not listed — their record stays in the
                    office, where it belongs."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={onRoll}
                  rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                  empty="No pupils have synced from the office yet."
                  columns={[
                    {
                      key: "adm",
                      header: "Admission no.",
                      cell: (r) => r.admission_no,
                    },
                    { key: "name", header: "Name", cell: (r) => r.name },
                    {
                      key: "class",
                      header: "Class",
                      cell: (r) => {
                        const name =
                          r.class_id === null
                            ? null
                            : className.get(`${r.branch ?? ""}::${r.class_id}`);
                        // A pupil with no class is charged no fees, so they
                        // read as paid up on the arrears page. Flagging it here
                        // is where somebody notices.
                        return name ? (
                          <GlassChip>{name}</GlassChip>
                        ) : (
                          <GlassChip tone="warning">no class set</GlassChip>
                        );
                      },
                    },
                    { key: "sex", header: "Sex", cell: (r) => r.gender || "—" },
                    {
                      key: "dob",
                      header: "Born",
                      cell: (r) => formatDay(r.date_of_birth) || "—",
                    },
                    {
                      key: "guardian",
                      header: "Guardian",
                      cell: (r) => r.guardian_name || "—",
                    },
                    {
                      key: "phone",
                      header: "Phone",
                      cell: (r) => r.guardian_phone || "—",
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
