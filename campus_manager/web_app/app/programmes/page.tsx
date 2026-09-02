import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Row extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  department_id?: number | null;
  faculty_id?: number | null;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Programmes() {
  return (
    <Page
      path="/programmes"
      load={async (s) => ({
        programmes: await resource<Row>("programmes", s),
        departments: await resource<Row>("departments", s).catch(() => []),
        faculties: await resource<Row>("faculties", s).catch(() => []),
        courses: await resource<Row>("courses", s).catch(() => []),
      })}
    >
      {({ programmes, departments, faculties, courses }) => {
        const department = new Map(
          departments.map((d) => [key(d.branch, d.id), d]),
        );
        const faculty = new Map(faculties.map((f) => [key(f.branch, f.id), f.name]));
        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Faculties" value={formatCount(faculties.length)} />
              <GlassKpiCard label="Departments" value={formatCount(departments.length)} />
              <GlassKpiCard label="Programmes" value={formatCount(programmes.length)} />
              <GlassKpiCard label="Courses" value={formatCount(courses.length)} />
            </GlassGrid>

            <GlassCard
              title="Programmes"
              note="What the campus offers, and who owns it."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={programmes}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No programmes have synced yet."
                  columns={[
                    { key: "name", header: "Programme", cell: (r) => r.name },
                    {
                      key: "dept",
                      header: "Department",
                      cell: (r) =>
                        r.department_id == null
                          ? "—"
                          : (department.get(key(r.branch, r.department_id))?.name ??
                            `#${r.department_id}`),
                    },
                    {
                      key: "faculty",
                      header: "Faculty",
                      cell: (r) => {
                        const d =
                          r.department_id == null
                            ? null
                            : department.get(key(r.branch, r.department_id));
                        const fid = d?.faculty_id ?? r.faculty_id;
                        return fid == null
                          ? "—"
                          : (faculty.get(key(r.branch, fid)) ?? `#${fid}`);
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
