import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Enrolment extends Record<string, unknown> {
  id: number;
  branch?: string;
  student_id: number;
  course_id: number;
  semester_id: number;
  score: number | null;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  registration_no?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * Marks, and nothing computed from them.
 *
 * No grade letters, no GPA, no classification. `grade_bands` and the
 * regulations that turn a score into a class live at the registry, which is
 * where transcripts are printed. A degree classification worked out here that
 * disagreed with the one on a student's transcript would be the worst kind of
 * wrong this product could produce.
 */
export default async function Results() {
  return (
    <Page
      path="/results"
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
        const marked = enrolments.filter((e) => e.score !== null);
        const average =
          marked.length > 0
            ? marked.reduce((t, e) => t + Number(e.score ?? 0), 0) / marked.length
            : null;

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Marked" value={formatCount(marked.length)} />
              <GlassKpiCard
                label="Still to mark"
                value={formatCount(enrolments.length - marked.length)}
              />
              <GlassKpiCard
                label="Average score"
                // An average of nothing is not zero; "0" would read as a
                // cohort where everybody failed.
                value={average === null ? "—" : average.toFixed(1)}
              />
            </GlassGrid>

            <GlassCard
              title="Results"
              note="Scores as the registry entered them. No grade or
                    classification is shown: the regulations that turn a score
                    into a class live at the registry, and a class worked out
                    here could disagree with the transcript it prints."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={marked}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="Nothing has been marked, or nothing has synced yet."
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
                      key: "score",
                      header: "Score",
                      numeric: true,
                      cell: (r) => Number(r.score ?? 0).toFixed(1),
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
