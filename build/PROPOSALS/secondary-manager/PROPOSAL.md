# Secondary Management — Proposal

**Status:** 🧪 Beta — built
**Created:** 2026-08-20

---

## Why it is not School Management with a setting

School Management carried a primary/secondary toggle for exactly one round.
The research that killed it is in
[`../../RESEARCH/uganda-secondary.md`](../../RESEARCH/uganda-secondary.md).

A Ugandan secondary school is not one system with two levels. It is **two
assessment regimes running side by side in the same building, both
mid-transition**:

| | O-level (S1–S4) | A-level (S5–S6) |
|---|---|---|
| Curriculum | New Lower Secondary, since 2020 | Aligned/abridged, S5 from 2025 |
| Assessment | **20% school-based + 80% UNEB** | **100% examination** |
| Papers | one set per subject | **two per subject** — Biology went from three |
| Grades | achievement levels A–E with descriptors | points: A=6 … E=2, **O=1**, F=0 |
| Subsidiaries | none | General Paper + Sub-Maths/ICT, 1 point or 0 |
| Project Work | **mandatory, reported standalone** | not applicable |
| Qualification | **Result 1 / Result 2**, a rule over the candidate | a points total |
| Aggregate, division | **removed outright** | never existed |

Both run at once. A single S4 and S6 sitting in the same school, on the same
day, produce two documents that share no column.

## And it will move again

Three changes are already on the calendar:

- **2026** — first UACE under the abridged curriculum. Two papers per subject.
- **2027** — pilot of the A-level grading reform.
- **2028** — A-level moves to A–E with competence descriptors and **20%
  continuous assessment**; Subsidiary Maths and ICT go; General Paper becomes
  Contemporary Studies.

So the numbers a reform can change are **rows, not constants**: paper counts,
assessment component weights, grade band thresholds. The 2028 change is two
edited rows on the Curriculum screen, not a release. There is a test that
proves it.

## What it does

- Level is set **per class**, so one school runs S1–S6.
- Marks are recorded **per paper per component per term**, and the paper count
  is read from the subject rather than assumed.
- A missing component is **missing, not zero** — an O-level subject with no
  continuous assessment submitted reports the exam mark it actually has.
- **Result 1 or Result 2 with the reason named**: fewer than eight subjects, a
  missing compulsory, no Project Work score, or nothing at grade D. A slip
  saying "Result 2" without saying why is useless to a head teacher.
- **UACE points** over the best three principals plus every subsidiary.
- **No aggregate and no division at either level.**
- Timetable **drafted as a table** — periods with real times, break and lunch
  as full-width bands — and **printed by class and by teacher**.
- Photographs on students and teachers, **optional throughout**; the fallback
  is initials, never a bundled silhouette.

## How it is arranged

Twelve destinations is a filing problem, not a list, so the sidebar is in
sections — **Academic**, **Finance**, **Operations** — with the Dashboard above
the first heading. Students and Teachers are adjacent because they are asked
about together, and the whole Operations section disappears for a class
teacher rather than leaving a heading with nothing under it.

- A **dashboard** of the three things a head teacher is answerable for: who is
  here, what has been marked, what has been paid. The uncomfortable figures
  are on it deliberately — candidates with no Project Work score are a Result 2
  each, and until now that was visible only to somebody who printed a slip.
- The **register filters by class first**, because six hundred students is not
  a list anybody scrolls. Selecting a learner opens their whole file beside it:
  admission number, **Learner Identification Number**, date of birth with age,
  gender, nationality, guardian and phone, subjects taken, and where they stand
  on fees — with the report card and the edit form under it.
- **Marks and Results are one tab, Exams**, because they are one job. The class
  and the term are chosen once and the three sections — marks entry, results,
  ranking — inherit them, which is what stops a term's marks being read against
  the wrong term.
- **Ranking** places a class by average mark at O-level and by UACE points at
  A-level, says at the top which it did, and **ties share a position**. Report
  cards generate one at a time or for the whole class at once; students with no
  marks are skipped and the count of them is reported, never silently dropped.

Both filters are dropdowns rather than rows of pills: a school five years old
has fifteen terms, and fifteen pills scroll off the side of the screen.

## What it deliberately does not do

Automatic timetable *generation*. This drafts and prints a timetable a human
arranges. Solving the scheduling problem is a product of its own.

