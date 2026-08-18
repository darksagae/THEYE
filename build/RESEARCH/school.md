# School Management — what the market ships

Sources: [Clast, "School management software
features"](https://clast.io/blog/school-management-software-features) ·
[OpenEduCat, buyer's
guide](https://openeducat.org/articles/school-management-software-buyers-guide/)
· [Gradelink, "15 best school management software for
2026"](https://gradelink.com/15-best-school-management-software-for-2026/)

## Table stakes

Every buyer's guide names the same seven. A product missing one of them is
eliminated on the feature grid.

| Feature | Have it? |
|---|---|
| Student records — admission number, class, guardian contact | **Yes** |
| Attendance, per student per day | **Yes** |
| Fee billing and receipting | **Yes** |
| **Gradebook and report cards** | Marks are stored; nothing reads them |
| **Timetable** | No |
| Parent portal / parent communication | No |
| Reporting — collections, arrears, attendance summaries | Partial |

Then the second tier, which separates a full suite from a fee desk:
admissions and enquiry tracking, library issue and return, transport routes
and fees, hostel allocation, staff HR and payroll, examination scheduling.

## Where we stand

`school_manager/` today:

| | |
|---|---|
| Screens | Fee desk, Students, Attendance, Books, Audit, Staff, Settings |
| Tables | `classes`, `students`, `fee_items`, `fee_payments`, `attendance`, `subjects`, `marks` |

The interesting line there is the last one. **`subjects` and `marks` already
exist and no screen touches them** — the schema anticipated a gradebook that
was never built. That is why report cards are the cheapest genuine gap to
close: the data model is already right, and the work is entry plus a PDF.

The fee desk posts to the shared double-entry ledger, so collections and
arrears are already books-accurate rather than a separate tally.

## Backlog

**1. Report cards** *(building now)*
Per-term marks entry per class and subject, a computed average and position,
and a printable card carrying the school's own name and logo. The single most
named feature we do not have, and the one a parent physically receives — which
makes it the feature a head teacher judges the software by.

**2. Timetable** *(building now)*
Periods per day, a grid per class, teacher assignment, and clash detection when
one teacher is placed in two rooms at once. Named as core in all three sources.

**3. Term and academic year as first-class entities**
`term` is a free-text column on `fee_items`, `fee_payments` and `marks` today,
so "Term 2" and "term 2" are different terms. Everything above compounds this;
it should be a table before either of them grows.

**4. Parent communication**
Guardian phone numbers are already captured. An SMS provider (Africa's Talking
is the sensible one for the region) turns arrears and absence into a message
rather than a phone call. This depends on the SMS integration already on the
roadmap for Q3.

**5. Admissions and enquiry tracking**

**6. Library, transport, hostel**
Genuinely separate modules. Worth doing only when a client asks for one; each
is roughly the size of the fee desk.

## Deliberately not planned

- **A parent portal as a web app.** Web platforms are out of scope for this
  suite. The same need is better served by SMS, which reaches a parent with no
  smartphone and no data — most of them, in the market these products are for.
- **Payroll.** A regulated, country-specific product in its own right.
