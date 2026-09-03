# Secondary Management

For **O-level and A-level secondary schools**. A THEYE till built on
**`shared/theye_pos`** (company profile, sign-in, sidebar shell, audit trail,
double-entry books) and **`shared/theye_ui`** (the glass/liquid theme and its
widgets), so it looks and behaves like every other THEYE product.

Only what makes this a secondary school lives in this directory.

## Why this is not School Management

`school_manager/` covers primary, where a pupil belongs to a class and sits the
same subjects as everyone else in it. Secondary diverges at A-level, and not in
vocabulary:

| | Primary | Secondary |
|---|---|---|
| A student takes | the class's subjects | **subjects they are entered for** |
| At A-level, subjects come as | — | a **combination** (`combinations`, `combination_subjects`) |
| A grade is | a mark and a band | O-level **achievement level**, A-level **principal grade with points** |
| The summary figure is | an average | A-level **total points**; O-level has none |
| Coursework is | folded into the mark | **Project Work**, its own line |

`student_subjects` and `combinations` are the tables with no primary-school
equivalent: a class no longer determines what a student sits.

## The result slip is two documents

`lib/services/result_slip_pdf.dart` builds both from one class, because the two
levels report differently and pretending otherwise is what makes school
software look foreign:

- **O-level** — the component breakdown (continuous assessment and
  examination), the achievement level with its descriptor, Project Work on its
  own line, and Result 1 or Result 2 with the reason spelled out.
- **A-level** — the paper count, the principal grade with its points,
  subsidiaries listed separately, and a total.

Neither prints an aggregate or a division. Both were removed from UCE with the
competency-based curriculum, and putting a number the ministry deleted onto a
document a parent receives would be worse than leaving a gap.

The slips are plain black on white and **ASCII only**: the built-in Helvetica
the `pdf` package uses has no glyph for an em dash and renders a tofu box,
which nobody notices until somebody is holding the paper.

## What is here

```
secondary_manager/
  lib/
    screens/     students, staff, curriculum, timetable, marks, exams,
                 results, ranking, attendance, fee desk, dashboard
    services/    result slips, timetable PDFs, receipts, student photos
    db/          the schema below
  control_app/   the office-side companion (secondary_control)
```

The schema carries `students`, `teachers`, `classes`, `subjects`,
`combinations` and `combination_subjects`, `student_subjects`, `terms`,
`marks`, `assessment_components`, `grade_scales` and `grade_bands`,
`project_work`, `timetable` and `periods`, `attendance`, `fee_items` and
`fee_payments`, and `policy`.

## Building it

Windows, Linux and macOS projects are all present. The release workflows build
from `.github/apps.json`, so a single app can be built on its own:

```
Build Linux Release    apps: secondary_manager
Build Windows Release  apps: secondary_manager
Build macOS Release    apps: secondary_manager
```

The Excel companion is `SecondaryManager_Template.xlsx`.
