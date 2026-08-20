# Uganda secondary: a curriculum that is still moving

Why `secondary_manager` is its own product, and why nothing about grading in it
is written in Dart.

The short version: Uganda's secondary system is not one system with two levels.
It is **two different assessment regimes running side by side in the same
school, both mid-transition, with a third change already dated.**

---

## O-level (S1–S4) — New Lower Secondary Curriculum

Rolled out 2020. First UCE sat under it in 2024; 2025 was the second cohort.

### Subjects

- **20 subjects** exist at this level; each school offers **12** of them.
- **S1–S2**: 11 compulsory subjects plus 1 elective.
  Compulsory: English, Mathematics, Biology, Chemistry, Physics (or General
  Science for learners with special needs), Geography, History and Political
  Education, Kiswahili, Entrepreneurship, Physical Education, Religious
  Education.
  Elective: Agriculture, ICT, a foreign language (French, German, Latin,
  Arabic, Chinese), a local language, Literature in English, Art and Design,
  Performing Arts, Technology and Design, Nutrition and Food Technology.
- **S3–S4**: a **minimum of 8 and a maximum of 9** subjects — 7 compulsory
  (Mathematics, English, Chemistry, Biology, Physics or General Science,
  Geography, History and Political Education) and **at most 2 electives**.

### Assessment

**20% school-based + 80% UNEB end-of-cycle examination.**

The 20% is not a single mark. It is built from formative work across the whole
four-year cycle, of which the named instrument is the **Activity of
Integration**, scored **1–3** against the **R.A.C.E.** guide:

| | |
|---|---|
| **R**elevance | how well the response fits the task |
| **A**ccuracy | whether it is correct |
| **C**oherency | logical flow and structure |
| **E**xcellency | insight beyond what was asked |

Teachers average the four years and submit that to UNEB.

**Project Work is mandatory and separate.** It is assessed on its own and
reported as a standalone component on the certificate — it is not folded into
any subject's grade.

### Grades

Achievement levels, describing competence rather than rank:

| Grade | Level | Meaning |
|---|---|---|
| **A** | Exceptional | applies knowledge creatively and innovatively in real-life situations |
| **B** | Outstanding | applies knowledge very well in real-life situations |
| **C** | Satisfactory | adequate competence, applied practically |
| **D** | Basic | the minimum competence required to apply knowledge |
| **E** | Elementary | below basic; struggles to apply knowledge |

**Divisions and aggregates are gone.** Removed outright, not renamed. The old
D1–F9 stanine scale went with them.

**UNEB publishes no fixed percentage boundaries** for A–E. Grades come out of a
standard-setting process over the combined CA and examination marks, done per
subject per year.

### The certificate

Not a division — a **Result**:

- **Result 1** — qualified. The bar is at least **grade D in at least one
  subject**. It is *not* "first grade", and it has been widely misread as one.
- **Result 2** — did **not** qualify. Because the candidate did not sit some
  compulsory subjects, or sat fewer than eight, or **has no Project Work
  score**.

---

## A-level (S5–S6) — Aligned/Abridged curriculum

This is the part most easily got wrong, and it is where a lot of published
commentary is out of date.

A full A-level overhaul was abandoned in November 2024 in favour of a
**stop-gap abridged curriculum**, reviewed subject by subject and rolled out to
**S5 entrants in 2025**. So S5 and S6 **are already on the new curriculum**, and
**2026 is the first UACE sat under it**.

### What changed now

- **29 subjects. No change to subject names or combinations.**
- Content overlaps removed, outdated concepts dropped, ideas that left the
  O-level curriculum integrated.
- Competency-based, learner-centred, with cross-cutting issues and
  project-based learning.
- **Examination papers reduced to two per subject.** This is the concrete,
  visible break — Biology, for example, went from three papers to two.
- Examinations emphasise **scenario-based tasks**. UNEB has published sample
  papers and scoring guides for the Aligned Advanced Secondary Curriculum.

### What did *not* change now

- **Continuous assessment has not been introduced at UACE.** A-level is still
  **100% final examination** while O-level is 80/20.
- **Grading is still the old points system.** For 2026:

| Principal subject | Points | | Subsidiary (General Paper, Sub-Maths/ICT) | Points |
|---|---|---|---|---|
| A | 6 | | Distinction (D1, D2) | 1 |
| B | 5 | | Credit (C3–C6) | 1 |
| C | 4 | | Pass (P7, P8) | 1 |
| D | 3 | | Fail (F9) | 0 |
| E | 2 (minimum principal pass) | | | |
| O | 1 (subsidiary pass at principal level) | | | |
| F | 0 | | | |

A candidate takes **three principal subjects**, plus General Paper and either
Subsidiary Mathematics or ICT. Total points are the three best principals plus
the subsidiaries. Most degree programmes require **at least two principal
passes**.

### What changes next

The grading reform is **2028**, piloting 2027:

- Grades **A–E with competence descriptors**, fewer categories.
- **Continuous assessment 20% / examination 80%**, matching O-level.
- Subsidiary Mathematics and ICT scrapped; **General Paper becomes
  Contemporary Studies**, covering health, gender and communication.

None of that is true yet. A product that implements it now is wrong for two
years; a product that cannot implement it is wrong from 2028.

---

## What this means for the software

Six things fall straight out, and together they are why secondary is its own
product rather than a setting on the primary one.

**1. Two live regimes in one school.** O-level on 80/20 with achievement
levels; A-level on 100% examination with points. Simultaneously, today, in
every school teaching S1–S6. So **level lives on the class**, not on the
install.

**2. Three dated changes already known.** A-level grading and subject list in
2028, and whatever follows the next O-level review. Grade scales, assessment
components and their weights are therefore **rows an operator edits**, not
constants in Dart.

**3. Marks belong to a paper, not a subject.** The paper count is a property of
the subject and it has just moved for every A-level subject. A product that
stores one mark per subject cannot record a Biology result correctly under
either the old shape or the new one.

**4. Project Work is not a subject.** It is a separate mandatory component, and
its absence invalidates the whole result rather than costing one grade.

**5. Certificate qualification is a rule over the candidate**, not a grade:
subject count, compulsory coverage, project work, and at least one D. A result
slip that says "Result 2" without naming which of those failed is useless to a
head teacher.

**6. Principal and subsidiary are roles, not subject types.** The same subject
is principal for one student and subsidiary for another. It belongs on the
student–subject link.

---

## Where we stand

`secondary_manager/` implements all six. `school_manager/` is now primary-only:
PLE aggregates over the best four subjects, divisions, one class teacher.

## Backlog

1. **UNEB candidate registration** — S4 and S6 entries with index numbers.
   Named as a selling point by several Ugandan vendors.
2. **Subject combinations as data with rules** — PCM, PCB, HEG are modelled as
   sets today; the *validity* rules (which combinations a school offers, what a
   student may switch to) are not.
3. **The 2028 A-level regime**, ready to switch on: a second grade scale and a
   CA component, both already expressible, needing only the seed data and a
   toggle.
4. **Automatic timetable generation.** Deliberately excluded: this product
   drafts and prints a timetable a human arranges. Solving the scheduling
   problem is a product of its own.
5. **Parent communication by SMS**, shared with `school_manager`.

## Deliberately not planned

- **Implementing the 2028 grading now.** It is not in force, and guessing at
  a scale that has not been published would put a fabricated grade on a
  certificate.
- **Fixed A–E percentage boundaries presented as UNEB's.** UNEB does not
  publish them. A school's internal boundaries are the school's, and the
  software says so.

---

Sources:
[UNEB explains the new grading system](https://www.monitor.co.ug/uganda/news/national/uneb-explains-new-grading-system-under-revised-curriculum-4921732)
· [Achievement levels A–E under NLSC](https://sunrise.ug/news/education/202602/uce-new-grading-system-uneb-achievement-levels)
· [Result 1 and Result 2 explained](https://www.ugbulletin.co.ug/new-uce-curriculum-grading-system-by-uneb-explained/)
· [O-level subject structure](https://observer.ug/education/highs-and-lows-in-new-olevel-curriculum/)
· [Gains and losses in the new O-level curriculum](https://www.monitor.co.ug/uganda/news/education/gains-and-losses-in-new-o-level-curriculum-1874374)
· [A-level curriculum: what's in, what's out](https://www.monitor.co.ug/uganda/news/education/a-level-curriculum-what-s-in-what-s-out--4942446)
· [Abridged A-level rollout plan](https://www.thekampalareport.com/latest/2025013146322/ncdc-develops-rollout-plan-for-abridged-a-level-transition-curriculum.html)
· [NCDC: no major changes to the A-level curriculum](https://observer.ug/education/no-major-changes-were-made-to-new-a-level-curriculum-ncdc/)
· [2026 UACE sample papers, Aligned Advanced Secondary Curriculum](https://exinetacademy.com/uneb-resources/2026-uace-uneb-sample-papers-and-scoring-guides-released-free-download-pdf-for-all-subjects/)
· [S6 grading set to change in 2028](https://www.monitor.co.ug/uganda/news/education/s6-candidates-grading-set-to-change-in-2028--5554890)
· [UACE points for 2026](https://www.ugandaliving.com/3603/uace-grading-system-and-result-release-guide-2026/)
· [UNEB sample papers for the NLSC](https://uneb.ac.ug/2024/03/26/nlsc_sample_papers/)

**Last updated:** 2026-08-20
