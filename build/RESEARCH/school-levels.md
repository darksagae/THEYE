# Primary, secondary, university — one product or three?

`school_manager/` was built against an assumption nobody wrote down: that a
school has **classes**, a **term**, a fixed **subject list**, a **class
teacher**, and a **position in class**. That is a Ugandan primary school. It is
mostly true of a secondary school and not true at all of a university.

This is the research behind splitting it.

Sources: [OpenEduCat, SMS vs SIS](https://openeducat.org/articles/student-management-system-vs-sis/)
· [OpenEduCat, SIS for higher education](https://openeducat.org/articles/sis-for-higher-education-universities/)
· [OpenEduCat, K-12](https://openeducat.org/solutions-k-12-schools/)
· [AcoSchool Uganda](https://acolyte-technologies.com/school-management-system-uganda)
· [SchoolAdmin Uganda](https://www.schooladmin.africa/)
· [ListEdTech, K-12 SIS market 2025](https://www.listedtech.com/blog/the-2025-k-12-sis-market/)
· [ListEdTech, higher-ed SIS market](https://listedtech.com/blog/north-american-sis-highered-market-share-january-2025-update/)
· [Primary vs secondary scheduling](https://www.timetablemaster.com/blogs/primary-vs-secondary-school-scheduling-differences)
· [Understanding the UNEB grading system](https://educationhubuganda.com/blog/parent-resources/understanding-uneb-grading-system)
· [UCE's new A–E achievement levels](https://sunrise.ug/news/education/202602/uce-new-grading-system-uneb-achievement-levels)

---

## The answer

| | |
|---|---|
| Primary and secondary | **One product, a setting.** `school_manager/` |
| University / tertiary | **Its own product.** `campus_manager/` |

## The market splits in the same place

At the top of the market the vendors do not overlap at all. PowerSchool is K-12
only and holds roughly a quarter of identified SIS implementations across the
US and Canada. Ellucian's Banner and Colleague are higher-education only. Two
separate industries with separate sales motions, and neither has crossed over.

Mid-market and African vendors do sell one configurable platform. OpenEduCat
says it is "configurable for K-12 schools, junior and senior colleges,
universities, vocational institutes… without custom development". Uganda's own
AcoSchool is a single product covering P1–S6 *and* tertiary institutions.

But read what AcoSchool actually says about each. For schools: "UCE/UACE
grading structure and UNEB reporting formats", "P1 to S6". For tertiary:
"semester-based fee billing", "faculty management", "transcript generation".
Different nouns all the way down. **Even the vendors who sell one product are
running two data models underneath it**, and the single badge is a sales
decision rather than an engineering one.

## Primary vs secondary: presentation and policy

Every difference the sources name fits the tables we already have.

| | Primary | Secondary |
|---|---|---|
| Teaching model | class teacher, 1–3 per class | subject teachers, 8–12 per class |
| Attendance | homeroom, whole day | period / subject |
| Scheduling complexity | low–moderate | high–very high |
| Subject combinations | fixed for the class | **electives** — students in one class sit different subjects |
| Rooms | homeroom | movement, labs |

`timetable` already stores a teacher per slot. `marks` already tolerates a
student having no mark for a subject, which is exactly what an elective looks
like from the data's point of view. Nothing here needs a second product; it
needs the product to know which kind of school it is.

## University: different at the root

| | School | University |
|---|---|---|
| A student belongs to | a class | a **programme**, and enrols in courses |
| Time is divided into | terms | semesters |
| A subject is | a subject | a **course with credit units** |
| The average is | a mean of scores | **credit-weighted GPA / CGPA** |
| The document is | a term's report card | a **cumulative transcript** |
| Above the class sits | nothing | faculty → department → programme |
| Contact of record | guardian | the student |
| Sitting twice | not modelled | **retakes**, under a policy |
| Fees are billed | per term, per class | per semester or per credit |

`enrolments(student, course, semester)` is a many-to-many that has no equivalent
in `students.class_id`. A credit-weighted GPA is not `AVG(score)`. A transcript
spans every semester, where a report card spans one term. Higher-ed sources also
describe course registration with prerequisites and clash prevention, grade
moderation, and transfer credits — none of which is a setting on `classes` and
`marks`.

Forcing this into `school_manager` would mean classes that are not classes and
averages that are not GPAs, and it would make the school product worse in order
to serve a university badly.

## Where we stand

`school_manager/` today: `classes`, `students`, `fee_items`, `fee_payments`,
`attendance`, `subjects`, `marks`, `timetable`. Screens: Fee desk, Students,
Attendance, Gradebook, Timetable, plus the shared Books / Audit / Staff /
Settings.

It is a working **primary** school system that has never been told so.

## Consequences we are choosing on purpose

**One level per install.** A school running a primary and a secondary section
under one name buys two installs, with two databases, two fee desks and two sets
of books. That is a real cost for a real kind of customer, and it is the chosen
trade-off rather than an oversight — level lives on the install, not on each
class, which keeps every screen and every query simpler. Revisit it when a
combined school actually asks.

**A national grading scale is not a constant.** UNEB has replaced UCE's D1–F9
grades with **A–E achievement levels** under the new lower-secondary
competency-based curriculum, and removed aggregates and divisions. PLE still
uses aggregates of the best four subjects; schools still hold historic results
on the old scale. `ReportCard.gradeFor` was a hardcoded A/B/C/D/F ladder in
Dart. Grade bands are now **rows in a table the operator can edit**, seeded per
level, because the alternative is being wrong in whichever year a ministry
changes its mind.

## Backlog

**School (primary/secondary)** — beyond what
[school.md](school.md) already lists:

1. **Period-level attendance** for secondary. The `attendance` table is keyed
   `UNIQUE(student_id, on_date)`; a period column widens it.
2. **Subject combinations as first-class objects** — "PCM", "HEG" — rather than
   per-student subject rows. Worth it once a school has more than a handful.
3. **UNEB candidate registration** — S4 and S6 entries, index numbers. Named by
   two of the Ugandan vendors as a selling point.
4. **Aggregate rules as data**, like the bands: best four for PLE, best eight
   for old UCE. Currently the count is a constant per level.

**University** — see `../PROPOSALS/campus-manager/PROPOSAL.md`.

## Deliberately not planned

- **A third level inside `school_manager`.** Covered above.
- **Multi-campus / multi-school in one install.** Different problem from
  multi-level, and the answer to it is the control portal, not a level setting.
- **National curriculum content** — schemes of work, lesson plans. That is a
  publishing product, not a management one.
