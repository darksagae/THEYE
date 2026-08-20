# Campus Management

For **universities and tertiary institutions**. Students enrol in courses each
semester, results are weighted by credit units, and the document at the end is a
cumulative transcript.

## Why this is not School Management

`school_manager/` covers primary and secondary, and which one is a setting.
A university is a different product because it differs at the root, not in
vocabulary:

| | School | University |
|---|---|---|
| A student belongs to | a class | a **programme**, and enrols in courses |
| Time is divided into | terms | semesters |
| A subject is | a subject | a **course with credit units** |
| The average is | a mean of scores | **credit-weighted GPA / CGPA** |
| The document is | a term's report card | a **cumulative transcript** |
| Sitting twice | not modelled | **retakes**, under a policy |

`enrolments(student, course, semester)` is a many-to-many with no equivalent in
`students.class_id`. The full reasoning, and the market evidence behind it, is
in [`../build/RESEARCH/school-levels.md`](../build/RESEARCH/school-levels.md).

## The two calculations that matter

Both are pure functions with tests pointed straight at them, because both are
where a product like this goes wrong.

**Credit-weighted GPA** — `Σ(points × credit units) / Σ(credit units)`, not a
mean of points. A three-credit fail costs three times a one-credit fail, or a
student passes a degree by doing well in the small courses. An unmarked
enrolment is skipped rather than counted as zero: a course still being taught
is not a fail, and treating it as one shows every student a collapsing GPA
mid-semester.

**Retakes** — a retaken course appears **twice on the transcript and once in
the CGPA**, on the best attempt or the last, whichever the institution's
regulation says. Averaging both is the classic bug: it produces a number
matching neither the regulation nor what the student was told. The transcript
footer states which rule was applied so it can be reconciled by hand.

The attempt number is computed by the database rather than passed in. A caller
supplying it would eventually produce two "attempt 1" rows and a transcript
that cannot say which sitting came first.

## Structure

Faculty → department → programme → course. Three levels above the course,
because that is what a university has, and because the credit units on a course
weight every GPA on every transcript. A course entered with the wrong credits is
wrong for everyone who ever sits it, so zero credits is refused outright.

## Grading

`grade_bands` are rows the institution edits, seeded with the five-point scale
most East African universities use. Same rule as School's, for the same reason:
a grading regulation belongs to the institution, not to the software.

`policy.retake_rule` is `best` or `last`. `policy.pass_mark` defaults to 50.

## Build

```bash
export PATH="$HOME/flutter/bin:$PATH"   # Flutter 3.38.3, pinned in .metadata
flutter pub get
flutter analyze && flutter test
flutter build linux --release
```

Seed a demo institution — two semesters, real retakes, a spread of fee
balances:

```bash
rm -rf ~/Theye/CampusManager
flutter test tool/seed_demo.dart        # the plain Dart SDK cannot compile
                                        # Flutter sources; this rides in on
                                        # the test harness
```

Sign in as `manager` / `manager`.

## Verifying it

The acceptance test that matters: **generate a transcript and check its CGPA by
hand** against the credit units printed on it. Every line carries its credits,
its grade and its points, so the arithmetic is reconcilable from the page
alone — which is the point of putting them there.

Then confirm a retaken course is listed for both attempts and counted once, and
that the footer names the rule that was applied.
