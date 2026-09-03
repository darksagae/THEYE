# Competitor research

What the established products in each category actually ship, what of that we
have, and what is worth building next.

| Product | Doc | Top gaps — now built |
|---|---|---|
| School Management | [school.md](school.md) | Gradebook, report cards, timetable |
| — school levels | [school-levels.md](school-levels.md) | Primary/secondary as a setting; university split out |
| Restaurant Management | [restaurant.md](restaurant.md) | Split/merge bill, 86 an item |
| Property Management | [property.md](property.md) | Automated late fees, rent roll + owner statement |
| Membership Management | [membership.md](membership.md) | Freeze/pause, at-risk members |
| — social platforms | [social-platforms.md](social-platforms.md) | Four publishing APIs, and which of them Uganda actually uses |

The top two gaps per product were built. Everything below them in each backlog
is written down rather than half-started.

## How to read these

Each doc has the same three sections:

- **Table stakes** — what buyers in that market treat as the baseline. A
  product missing one of these loses the deal on the feature grid, before
  anyone looks at the software.
- **Where we stand** — an honest inventory of the tables and screens that exist
  today, taken from the code rather than from the roadmap.
- **Backlog** — the gaps, ordered. Items marked **built** shipped; the rest are
  written down rather than half-built.

Two are odd ones out. [school-levels.md](school-levels.md) answers a product
question rather than a feature one — whether primary, secondary and university
are one product or three — and its conclusion is why `campus_manager/` exists
separately from `school_manager/`.

[social-platforms.md](social-platforms.md) is a constraints doc rather than a
competitor one. The competitors there are free and good; what decides the shape
of the product is what Facebook, Instagram, YouTube and TikTok permit through
their APIs, which turns out to be far less than their marketing suggests and
far more than most write-ups claim. It also records the finding that reorders
the whole thing: Uganda's platform ranking is the reverse of the one these
tools are built around.

## What this research is not

It is not a plan to clone anyone. The established products are US and
Europe-first: they assume card processing, a credit bureau for tenant
screening, a payroll provider, and an always-on connection. THEYE's products
are offline-first tills for businesses that take cash and mobile money. Several
"table stakes" features are therefore listed and deliberately **not** planned —
they are noted as such rather than left looking like oversights.

**Last updated:** 2026-08-26
