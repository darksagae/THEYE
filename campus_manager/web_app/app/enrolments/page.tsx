import { GlassCard, GlassChip, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount, formatDay } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Enrolment extends Record<string, unknown> {
  id: number;
  branch?: string;
  student_id: number;
  course_id: number;
  semester_id: number;
  attempt: number;
  score: number | null;
  enrolled_at: string;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  registration_no?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

export default async function Enrolments() {
  return (
    <Page
      path="/enrolments"
      load={async (s) => ({
        enrolments: await resource<Enrolment>("enrolments", s),
        students: await resource<Named>("students", s),
        courses: await resource<Named>("courses", s).catch(() => []),
        semesters: await resource<Named>("semesters", s).catch(() => []),
      })}
    >
      {({ enrolments, students, courses, semesters }) => {
        const student = new Map(students.map((s) => [key(s.branch, s.id), s]));
        const course = new Map(courses.map((c) => [key(c.branch, c.id), c.name]));
        const semester = new Map(
          semesters.map((s) => [key(s.branch, s.id), s.name]),
        );
        // An attempt above the first is a retake, which is the thing a registry
        // actually watches for on this screen.
        const retakes = enrolments.filter((e) => Number(e.attempt) > 1);

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Enrolments" value={formatCount(enrolments.length)} />
              <GlassKpiCard
                label="Retakes"
                value={formatCount(retakes.length)}
                direction={retakes.length > 0 ? "down" : "up"}
              />
            </GlassGrid>

            <GlassCard
              title="Enrolment"
              note="Who is taking what, and for the how-manyth time."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={enrolments}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No enrolments have synced yet."
                  columns={[
                    {
                      key: "student",
                      header: "Student",
                      cell: (r) => {
                        const s = student.get(key(r.branch, r.student_id));
                        return s
                          ? `${s.name}${s.registration_no ? ` (${s.registration_no})` : ""}`
                          : `#${r.student_id}`;
                      },
                    },
                    {
                      key: "course",
                      header: "Course",
                      cell: (r) =>
                        course.get(key(r.branch, r.course_id)) ?? `#${r.course_id}`,
                    },
                    {
                      key: "sem",
                      header: "Semester",
                      cell: (r) =>
                        semester.get(key(r.branch, r.semester_id)) ??
                        `#${r.semester_id}`,
                    },
                    {
                      key: "attempt",
                      header: "Attempt",
                      cell: (r) =>
                        Number(r.attempt) > 1 ? (
                          <GlassChip tone="warning">retake {r.attempt}</GlassChip>
                        ) : (
                          "first"
                        ),
                    },
                    {
                      key: "when",
                      header: "Enrolled",
                      cell: (r) => formatDay(r.enrolled_at),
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
