import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Mark extends Record<string, unknown> {
  id: number;
  branch?: string;
  student_id: number;
  subject_id: number;
  term_id: number;
  component_id: number | null;
  paper: string;
  score: number;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  admission_no?: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/**
 * Marks as a school reads them: a pupil, a subject, a term, a score.
 *
 * No grade letters here. The bands live in `grade_bands`, which every school
 * sets differently, and inventing a scale on the web would put a different
 * grade on the same mark than the report card the office prints.
 */
export default async function Exams() {
  return (
    <Page
      path="/exams"
      load={async (s) => ({
        marks: await resource<Mark>("marks", s),
        students: await resource<Named>("students", s),
        subjects: await resource<Named>("subjects", s),
        terms: await resource<Named>("terms", s),
      })}
    >
      {({ marks, students, subjects, terms }) => {
        const pupil = new Map(students.map((s) => [key(s.branch, s.id), s]));
        const subject = new Map(subjects.map((s) => [key(s.branch, s.id), s.name]));
        // Secondary keys a mark to a term row rather than to a term's name, so
        // the label has to be looked up. Reading `m.term` — which the primary
        // school's page does — would print "undefined" on every line here.
        const termName = new Map(terms.map((t) => [key(t.branch, t.id), t.name]));
        const average =
          marks.length > 0
            ? marks.reduce((t, m) => t + Number(m.score ?? 0), 0) / marks.length
            : null;

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="Marks recorded" value={formatCount(marks.length)} />
              <GlassKpiCard label="Subjects" value={formatCount(subjects.length)} />
              <GlassKpiCard label="Terms" value={formatCount(terms.length)} />
              <GlassKpiCard
                label="Average score"
                // An average of nothing is not zero. "0" would read as a
                // school where every pupil failed.
                value={average === null ? "—" : average.toFixed(1)}
              />
            </GlassGrid>

            <GlassCard
              title="Exam marks"
              note="What the office has entered. Grades are not shown: each
                    school sets its own bands, and a grade worked out here could
                    disagree with the report card the office prints."
            >
              <div style={{ marginTop: 16 }}>
                <GlassTable
                  rows={marks}
                  rowKey={(r) => key(r.branch, r.id)}
                  empty="No marks have synced yet."
                  columns={[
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
                      key: "subject",
                      header: "Subject",
                      cell: (r) =>
                        subject.get(key(r.branch, r.subject_id)) ??
                        `#${r.subject_id}`,
                    },
                    {
                      key: "term",
                      header: "Term",
                      cell: (r) =>
                        termName.get(key(r.branch, r.term_id)) ?? `#${r.term_id}`,
                    },
                    {
                      key: "paper",
                      header: "Paper",
                      cell: (r) => r.paper || "—",
                    },
                    {
                      key: "score",
                      header: "Score",
                      numeric: true,
                      cell: (r) => Number(r.score ?? 0).toFixed(0),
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
