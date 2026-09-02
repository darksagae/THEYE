import { GlassCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";

export const dynamic = "force-dynamic";

interface Slot extends Record<string, unknown> {
  id: number;
  branch?: string;
  class_id: number;
  day: number;
  period: number;
  subject_id: number;
  teacher: string;
}

interface Named extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
}

const key = (branch: unknown, id: unknown) => `${String(branch ?? "")}::${id}`;

/** The schema stores 1–7 with Monday as 1, which is not JavaScript's numbering. */
const DAYS = [
  "",
  "Monday",
  "Tuesday",
  "Wednesday",
  "Thursday",
  "Friday",
  "Saturday",
  "Sunday",
];

export default async function Timetable() {
  return (
    <Page
      path="/timetable"
      load={async (s) => ({
        slots: await resource<Slot>("timetable", s),
        classes: await resource<Named>("classes", s),
        subjects: await resource<Named>("subjects", s),
      })}
    >
      {({ slots, classes, subjects }) => {
        const className = new Map(classes.map((c) => [key(c.branch, c.id), c.name]));
        const subjectName = new Map(
          subjects.map((s) => [key(s.branch, s.id), s.name]),
        );
        // Class, then day, then period. The portal can only order by one
        // column, and a timetable sorted by day alone interleaves every class.
        const ordered = [...slots].sort(
          (a, b) =>
            String(className.get(key(a.branch, a.class_id)) ?? "").localeCompare(
              String(className.get(key(b.branch, b.class_id)) ?? ""),
            ) ||
            Number(a.day) - Number(b.day) ||
            Number(a.period) - Number(b.period),
        );

        return (
          <GlassCard
            title="Timetable"
            note="Every class's week as the office set it."
          >
            <div style={{ marginTop: 16 }}>
              <GlassTable
                rows={ordered}
                rowKey={(r) => key(r.branch, r.id)}
                empty="No timetable has synced yet."
                columns={[
                  {
                    key: "class",
                    header: "Class",
                    cell: (r) =>
                      className.get(key(r.branch, r.class_id)) ?? `#${r.class_id}`,
                  },
                  {
                    key: "day",
                    header: "Day",
                    cell: (r) => DAYS[Number(r.day)] ?? String(r.day),
                  },
                  {
                    key: "period",
                    header: "Period",
                    numeric: true,
                    cell: (r) => String(r.period),
                  },
                  {
                    key: "subject",
                    header: "Subject",
                    cell: (r) =>
                      subjectName.get(key(r.branch, r.subject_id)) ??
                      `#${r.subject_id}`,
                  },
                  {
                    key: "teacher",
                    header: "Teacher",
                    cell: (r) => r.teacher || "—",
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
