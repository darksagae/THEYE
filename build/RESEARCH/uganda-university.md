# Uganda university: the regulations `campus_manager` has to obey

Researched now, built next round. Recorded here so none of it is lost.

The primary source is Makerere's *Guidelines: Operations of the
Semester/Credit Unit System, Undergraduate Programmes*, which most Ugandan
universities' own regulations track closely.

---

## Assessment

Every course is assessed in **two parts**:

- **Coursework** (progressive/continuous assessment) — **not less than 30% nor
  more than 40%** of the total marks. It must consist of **at least one test
  and one take-home assignment, or two tests**.
- **University Examination** — a **maximum of 70%**.

`campus_manager` currently stores one score per enrolment and has no components
at all. That is the largest single gap.

## Grading

The scale, verbatim:

| Marks | Grade | Points | Interpretation |
|---|---|---|---|
| 90–100 | A+ | 5.0 | Exceptional |
| 80–89 | A | 5.0 | Excellent |
| 75–79 | B+ | 4.5 | Very good |
| 70–74 | B | 4.0 | Good |
| 65–69 | C+ | 3.5 | Fairly good |
| 60–64 | C | 3.0 | Fair |
| 55–59 | D+ | 2.5 | Pass |
| 50–54 | D | 2.0 | Marginal pass |
| 45–49 | E | 1.5 | Marginal fail |
| 40–44 | E- | 1.0 | Clear fail |
| Below 40 | F | 0.0 | Bad fail |

**Pass mark is 50% — grade D.** Credits are earned at D or better.

Our seeded default is missing **A+** and **E-**, and has E at 1.0 rather than
1.5. Worth correcting even though the bands are editable.

## Credit units and load

- A **Credit Unit is one contact hour per week per semester**, or a series of
  **15 contact hours**.
- **Normal semester load: 15–21 CU.**
- **Maximum semester load: 28 CU** — the headroom exists specifically so a
  student can carry retakes.

Courses are categorised **Core, Elective, Pre-requisite or Audited**. Not all
courses in a programme may be core. An audited course earns no credit unit.

## Retakes

- A student **shall retake** a course when next offered if they failed it at
  the first assessment, in order to reach the 50% pass mark.
- Failing the **same** course at the **second** assessment earns a **warning**.
- Failing it at the **third** assessment means **discontinuation**.
- A student **may** retake a course they passed, to improve a low grade. If the
  retake is **not better, the first sitting stands on the transcript**.
- **Conceded pass**: discretionary, only after at least three attempts, using
  the better grade, and only where the CGPA will still be at least 2.0.

Our `best` rule is right for the voluntary-improvement case and wrong for a
compulsory retake, which is a different rule with a different reason.

## Progression

- **Normal Progress** — passed every course registered for that semester. Not
  merely the core ones.
- **Probationary Progress** — **CGPA below 2.0**. The student progresses,
  carrying the failed course forward as a retake.
- **Discontinuation** — three failures of the same course, or **overstaying a
  programme by more than two years**. Other institutions add three consecutive
  probations.

None of this exists in `campus_manager` today.

## Classification

| Class | CGPA |
|---|---|
| First Class | 4.40 – 5.00 |
| Second Class, Upper Division | 3.60 – 4.39 |
| Second Class, Lower Division | 2.80 – 3.59 |
| Pass | 2.00 – 2.79 |

Our bands already match this exactly.

**Higher degrees are not classified.** Masters and PhD get no class. Our
`classification` getter would currently award a Masters student a First Class,
which is wrong against the regulation.

## Intakes and study modes

- **Three intakes a year**, commonly **January, May and August** — names vary
  by institution (UCU calls them Advent, Easter and Trinity; KIU uses January,
  April and August).
- **Study modes**: **day, evening and weekend**, plus distance/external.
  Evening and weekend programmes are aimed at working students, and a
  university runs the same programme across several modes at once.

Neither is modelled. An intake is not the same thing as a semester — a student
belongs to an intake for their whole programme, and sits semesters within it.

## Award levels

Certificate, Diploma, **Bachelors**, Postgraduate Diploma, **Masters**, **PhD**.

- Masters: 1–3 years, by coursework and examination, research and dissertation,
  or a combination.
- PhD: minimum 3 years, by research and dissertation. The thesis goes to at
  least two examiners, **one external to the university**.

## Backlog for `campus_manager`

In priority order:

1. **Assessment components** — coursework 30–40% and examination ≤70%, with the
   weights as editable data and the split shown on the transcript.
2. **Progression** — normal / probation / discontinued, computed per semester,
   with the reason named.
3. **Retake rules proper** — compulsory versus improvement, the warning at the
   second failure, discontinuation at the third.
4. **Intakes and study modes** — on the student, not the semester.
5. **Award levels**, with **no classification on higher degrees**.
6. **The full Makerere grade scale**, including A+ and E-.
7. Semester load validation against 15–21 CU normal, 28 CU maximum.
8. Prerequisites and clash checking on enrolment.
9. Conceded pass, as a discretionary board action with an audit entry.

---

Sources:
[Makerere: Guidelines, Operations of the Semester/Credit Unit System](https://policies.mak.ac.ug/sites/default/files/policies/GUIDELINES_OPERATIONS_OF_THE_SEMESTER%28undergraduate%20programmes.pdf)
· [Makerere grading](https://mak.ac.ug/students/grading)
· [UCU undergraduate academic regulations](https://ucu.ac.ug/Downloads/under-grad-student-hand-book.pdf)
· [Busitema academic handbook](https://busitema.ac.ug/sites/default/files/services_files/Academic-Hand-Book.pdf)
· [Discontinued at university, how does one proceed?](https://www.monitor.co.ug/uganda/news/education/discontinued-at-university-how-does-one-proceed--1793288)
· [Policies on retakes crippling students' academic progress](https://www.monitor.co.ug/uganda/news/education/policies-on-retakes-crippling-students-academic-progress-1754778)
· [UCU admission announcements — three intakes](https://ucu.ac.ug/admission-announcements/)
· [KIU academic calendar](https://kiu.ac.ug/academics.php?i=academic-calendar)
· [Ndejje evening and distance programmes](https://ndejjeuniversity.ac.ug/admissions/)

**Last updated:** 2026-08-20
