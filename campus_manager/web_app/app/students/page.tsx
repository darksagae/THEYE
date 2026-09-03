import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Student extends Record<string, unknown> {
  id: number;
  branch?: string;
  registration_no?: string;
  admission_no?: string;
  name: string;
  programme_id?: number | null;
  intake_id?: number | null;
  active?: number;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Students() {
  return (
    <Page
      path="/students"
      load={async (s) => ({
        students: await resource<Student>("students", s),
        programmes: await resource<Named>("programmes", s).catch(() => []),
      })}
    >
      {({ students, programmes }) => {
        const programme = new Map(
          programmes.map((p) => [key(p.branch, p.id), p.name]),
        );
        // `active` is absent on some versions of this schema. Treating a
        // missing column as "on the roll" is the safe reading — the alternative
        // hides every student on an older sync.
        const onRoll = students.filter(
          (s) => s.active === undefined || Number(s.active) === 1,
        );
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="On roll" value={formatCount(onRoll.length)} />
              <GlassKpiCard
                label="Programmes"
                value={formatCount(programmes.length)}
              />
            </GlassGrid>

            <GlassCard title="Students" note="Everyone the registry has on roll.">
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={onRoll}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No students have synced yet."
                  columns={[
                    {
                      key: "reg",
                      header: "Registration",
                      cell: (r) => String(r.registration_no ?? r.admission_no ?? `#${r.id}`),
                    },
                    { key: "name", header: "Name", cell: (r) => r.name },
                    {
                      key: "programme",
                      header: "Programme",
                      cell: (r) => {
                        const p =
                          r.programme_id == null
                            ? null
                            : programme.get(key(r.branch, r.programme_id));
                        return p ? (
                          <GlassChip>{p}</GlassChip>
                        ) : (
                          <GlassChip tone="warning">none set</GlassChip>
                        );
                      },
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
