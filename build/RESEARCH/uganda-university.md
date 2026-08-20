# Uganda university: the regulations `campus_manager` has to obey

Researched over two rounds and now built into schema v2. Kept as the record
of *why* each number in the product is what it is.

The primary source is Makerere's *Guidelines: Operations of the
Semester/Credit Unit System, Undergraduate Programmes*, which most Ugandan
universities' own regulations track closely, plus Makerere's published
examinations and grading regulations.

---

## Assessment

Every course is assessed in **two parts**:

- **Coursework** (progressive/continuous assessment) — **not less than 30% nor
  more than 40%** of the total marks. It must consist of **at least one test
  and one take-home assignment, or two tests**.
- **University Examination** — a **maximum of 70%**.

This was the largest single gap: `campus_manager` stored one score per
enrolment and had no components at all. It now records a mark per component
and computes the total, and the weights are validated against the rule above
as a **set** — coursework 30–40 *in total*, examination ≤70, the whole thing
adding to 100. Checking each row on its own would let 40 and 70 through and
produce marks out of 110.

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

The shipped default was missing **A+** and **E-**, and had E at 1.0 rather
than 1.5. Corrected, and the v2 migration corrects an existing install too —
but **only if the operator has not edited the bands**. A university that set
its own scale has made a decision, and a migration is not the place to
overrule it.

Note that **A+ and A are both worth 5.0**. The scale tops out; a mark of 95
earns the same points as 85 and only the letter differs.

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
- A retake is the **whole course**, not just the paper: "one repeats not only
  the exam as was the case in the past, but the course works and lectures as
  well". The student must attend the lectures and satisfy the coursework
  component again.
- Failing the **same** course at the **second** assessment earns a **warning**.
- Failing it at the **third** assessment means **discontinuation**.
- **"A student shall not be allowed to accumulate more than five retake
  Courses at a time."** Verbatim, from Makerere's examinations regulations.
  This is the rule that forces a student to stay back and clear the backlog
  rather than stacking a sixth retake on top — students at MUBS "are advised
  to stay back a semester when they have a CGPA below 2.0 or accumulate more
  than five retakes". A student is allowed **at most two stay-put periods,
  each an academic year**.
- After a retake, **the better of the two grades** counts toward the CGPA.
- A student **may** retake a course they passed, to improve a low grade. If the
  retake is **not better, the first sitting stands on the transcript**.
- A **final-year student whose results have already been classified** by the
  college board and who has qualified for the award **may not retake**
  anything.
- **Conceded pass**: discretionary, only after at least three attempts, using
  the better grade, and only where the CGPA will still be at least 2.0.

Our `best` rule is right for the voluntary-improvement case and wrong for a
compulsory retake, which is a different rule with a different reason.

## Progression

- **Normal Progress** — passed every course registered for that semester. Not
  merely the core ones.
- **Probationary Progress** — **CGPA below 2.0**. The student progresses,
  carrying the failed course forward as a retake.
- **Discontinuation** — three failures of the same course, **overstaying a
  programme by more than two years**, or accumulating **three consecutive
  probations** (CGPA below 2.00 for three consecutive semesters). The last of
  these is Makerere's own rule, not just other institutions'.

A fourth state falls out of the first two and is the commonest of all: a
student with a healthy CGPA who failed one course. They are not on probation
and they have not made normal progress either — they are **carrying a
retake**, and saying so is more use to a registrar than forcing them into
whichever of the two boxes fits worse.

## Classification

| Class | CGPA |
|---|---|
| First Class | 4.40 – 5.00 |
| Second Class, Upper Division | 3.60 – 4.39 |
| Second Class, Lower Division | 2.80 – 3.59 |
| Pass | 2.00 – 2.79 |

Our bands already match this exactly.

**Higher degrees are not classified.** Only bachelors students are classified
into first, second-class honours and pass degrees; **Masters and PhD awards
carry no class at all**. Our `classification` getter would currently award a
Masters student a First Class, which is wrong against the regulation.

One documented exception, not modelled: medical and veterinary degrees may be
awarded with **distinction** or **credit**. Backlog, not day one.

## Intakes and study modes

**Correction to an earlier note in this file.** It is not "three intakes,
January/May/August". The number *and* the months differ by institution:

| Institution | Intakes | Months |
|---|---|---|
| **Makerere** | **one** | August (Semester I Aug–Dec, Semester II Jan–May, then a **recess term** Jun–Aug) |
| Uganda Christian | three | September (Advent), January (Easter), May (Trinity) |
| Kampala International | three | January, April, August |
| UTAMU | three | January, May, September |
| Cavendish | three | including an August intake |

So the country's largest university runs **one** intake a year and the private
universities run three under three different sets of names. Any hardcoded list
of intake months is wrong for somebody, which is the whole argument for
intakes being **rows the operator names**.

Makerere also runs a **recess term** after Semester II — a third teaching
period, not an intake.

- **Study modes**: **day, evening and weekend**, plus distance/external.
  Evening and weekend programmes are aimed at working students, and a
  university runs the same programme across several modes at once. The mode
  is a property of the **student**, not the programme.

An intake is not the same thing as a semester — a student belongs to an intake
for their whole programme, and sits semesters within it.

## Award levels

Certificate, Diploma, **Bachelors**, Postgraduate Diploma, **Masters**, **PhD**.

- Masters: 1–3 years, by coursework and examination, research and dissertation,
  or a combination.
- PhD: minimum 3 years, by research and dissertation. The thesis goes to at
  least two examiners, **one external to the university**.

## Built (schema v2)

1. ✅ **Assessment components** — coursework 30–40% and examination ≤70%,
   validated as a set and as a total, editable on the Regulations screen,
   entered per component and shown on the transcript.
2. ✅ **Progression** — normal / carrying retakes / probation / discontinued,
   computed at a semester, with the reason named.
3. ✅ **Retake rules** — warning at the second failure, discontinuation at the
   third, a fourth sitting refused, and the **five-at-a-time cap** enforced
   per semester.
4. ✅ **Intakes and study modes** — intakes as named rows, mode on the student.
5. ✅ **Award levels**, with **no classification on higher degrees**.
6. ✅ **The full Makerere grade scale**, A+ through E- with interpretations,
   corrected by migration only where the operator had not edited it.
7. ✅ Semester load validated against the 28 CU ceiling; audited courses
   excluded from the load and from the GPA.

Two further bugs found while building, both fixed with tests:

- Re-weighting the assessment split **destroyed every component mark already
  entered**, because the rows were replaced rather than updated and
  `component_scores` cascades on delete.
- `creditsEarned` counted any course with non-zero grade points. A mark of 49
  is an E — 1.5 points, no credit. The total a graduation board checks was
  inflated by every course a student nearly passed.

## Still backlog

1. Prerequisites and timetable clash checking on enrolment.
2. Conceded pass, as a discretionary board action with an audit entry.
3. Overstay: discontinuation after more than two years beyond the programme
   length, and the two-period stay-put cap.
4. Recess term as a third teaching period.
5. Distinction / credit on medical and veterinary awards.
6. The improvement retake proper — a voluntary retake that is *not* better
   must leave the first sitting standing, which is a different rule from
   "count the best attempt".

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

Additional sources for the second round:
[Makerere: Examinations](https://mak.ac.ug/students/examinations)
· [Makerere academic calendar — one intake, August, plus a recess term](https://mak.ac.ug/students/academic-calendar)
· [UCU intakes: Advent, Easter, Trinity](https://ucu.ac.ug/admission-announcements/)
· [UTAMU — January, May, September](https://utamu.ac.ug/)
· [Ndejje — day, evening, weekend and in-service](https://ndejjeuniversity.ac.ug/admissions/)

**Last updated:** 2026-08-20 (second round: retake cap, probation count,
intake correction, award classification)
