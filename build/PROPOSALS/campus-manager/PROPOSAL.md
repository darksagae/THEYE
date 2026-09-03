# Campus Management — Proposal

**Status:** 🧪 Beta — built
**Created:** 2026-08-20

---

## Why it is not School Management with a setting

The question was whether primary, secondary and university are one product or
three. The research is in [`../../RESEARCH/school-levels.md`](../../RESEARCH/school-levels.md);
the answer is two.

Primary and secondary differ in vocabulary and reporting, which is a setting on
`school_manager`. A university differs at the root:

| | School | University |
|---|---|---|
| A student belongs to | a class | a **programme**, and enrols in courses |
| Time is divided into | terms | semesters |
| A subject is | a subject | a **course with credit units** |
| The average is | a mean of scores | **credit-weighted GPA / CGPA** |
| The document is | a term's report card | a **cumulative transcript** |
| Above the class sits | nothing | faculty → department → programme |
| Sitting twice | not modelled | **retakes**, under a policy |
| Fees are billed | per term, per class | per semester |

`enrolments(student, course, semester)` is a many-to-many that has no
equivalent in `students.class_id`. Forcing it into `classes` and `marks` would
mean classes that are not classes and averages that are not GPAs — making the
school product worse in order to serve a university badly.

The market agrees: PowerSchool is K-12 only, Ellucian is higher-ed only, and
even the vendors selling one badge across both run two data models under it.

## Scope

- [x] Point-of-sale / management system
- [x] Desktop — Windows and Linux, the same targets as every other till

## What it reuses

Everything structural. `theye_ui` for the glass/liquid theme and widgets;
`theye_pos` for the company profile, storage, sign-in, the sidebar shell, the
setup wizard, the audit trail, the double-entry books and the eight core
tables. A student's fees post to the same ledger as a shop's takings.

What it does **not** reuse is the school's academic model, which is the whole
point.

## Data

`campus_manager/lib/db/campus_manager_database.dart`, version 1.

`faculties`, `departments`, `programmes`, `courses` (with `credit_units`),
`semesters`, `students`, `enrolments` (with `attempt`), `fee_payments`,
`grade_bands`, `policy`.

Two decisions worth recording:

- **`attempt` is computed, never passed in.** It is one more than however many
  times this student has already sat this course. A caller supplying it would
  eventually produce two "attempt 1" rows and a transcript that cannot say
  which sitting came first.
- **Grade bands are rows, not a constant** — the same rule School now follows,
  for the same reason: a grading regulation belongs to the institution, not to
  the software.

## The two calculations that matter

Both are pure functions with tests against them directly, because both are
where this kind of product goes wrong.

**Credit-weighted GPA.** `Σ(points × credit units) / Σ(credit units)`, not a
mean of points. A three-credit fail has to cost three times a one-credit fail,
or a student passes a degree by doing well in the small courses. An unmarked
enrolment is skipped entirely rather than counted as zero — a course still
being taught is not a fail.

**Retakes.** A retaken course appears **twice on the transcript and once in the
CGPA**, on the best attempt or the last, whichever the institution's regulation
says. Silently averaging both attempts is the classic bug and produces a number
matching neither the regulation nor what the student was told. The transcript
footer states which rule was applied, so it can be reconciled.

## Screens

| Screen | Contents |
|---|---|
| Fees Desk | Per-semester balance, payment, receipt, straight to the books |
| Students | Admission against a programme and year of study |
| Enrolment | Course registration per student per semester |
| Results | A course register per semester, for marks entry |
| Transcripts | Full record on screen, and the PDF |
| Programmes | Faculty → department → programme → course, and semesters |

Plus the shared Books, Staff, Settings and Audit tabs.

## Status

**Built.** 26 tests, `flutter analyze` clean, Linux release builds.

Verified in the running app on seeded data: a transcript whose semester GPA
(45/13 = 3.46) and CGPA (74/20 = 3.70, retake counted once) were checked by
hand against the credit units printed on it.

## Still open

The backlog, deliberately written down rather than half-built:

1. **Prerequisites and clash checking** on enrolment. Named by every
   higher-ed source; needs a `prerequisites` table and a timetable first.
2. **Grade moderation** — a mark changed by a board, with who and why, above
   the lecturer's entry.
3. **Student self-service.** Out of scope for this suite, which ships native
   apps rather than web portals.
4. **Transfer credits** from another institution, which appear on a transcript
   but must not enter the CGPA.
5. **Hostel and research administration** — separate modules, each the size of
   a screen or three.


---

## Round two: the regulations, built in

The first version modelled the *shape* of a university — faculties,
programmes, courses with credit units, semester enrolment, credit-weighted
GPA. What it did not model was the **rulebook**, and a university is mostly
rulebook. The research is in
[`../../RESEARCH/uganda-university.md`](../../RESEARCH/uganda-university.md).

Schema v2 adds, with a migration that keeps every existing result:

| | |
|---|---|
| **Assessment components** | Coursework 30–40%, examination ≤70%, adding to 100. Validated as a set, not row by row. Marks go in per component; the total is computed, never typed |
| **Progression** | Normal / carrying retakes / probationary / discontinued, computed at a semester, **with the reason named** |
| **Retakes** | Warning at the second failure of a course, discontinuation at the third, a fourth sitting refused, and the **five-at-a-time cap** enforced per semester |
| **Intakes** | Rows the university names. Makerere runs **one** a year; private universities run three under three different sets of names |
| **Study modes** | Day, evening, weekend, distance — on the student, because one programme runs across several at once |
| **Award levels** | Certificate to PhD, and **higher degrees are not classified** |
| **Course categories** | Core, elective, prerequisite, audited. An **audited course earns no credit unit** and stays out of the load and the GPA |
| **Grade scale** | The published Makerere scale, A+ through E- with interpretations |
| **Regulations screen** | Every one of those numbers, editable, with the rule stated beside it |

### Three bugs this round found

Worth recording, because each was silent:

1. **A Masters transcript printed "First Class."** The classification getter
   answered for every award level. Higher degrees carry no class at all.
2. **Re-weighting the assessment split destroyed every mark already entered.**
   The component rows were replaced rather than updated, and `component_scores`
   cascades on delete.
3. **`creditsEarned` counted any course with non-zero grade points.** A mark of
   49 is an E: 1.5 points, no credit. The total a graduation board checks was
   inflated by every course a student nearly passed.

All three have tests that fail without the fix.
