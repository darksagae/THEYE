# THEYE Build Pipeline

This directory contains the planning, specifications, and roadmap for software and features to be added to the THEYE product suite.

## Structure

```
build/
├── README.md                    # This file
├── ROADMAP.md                   # Master roadmap of planned products
├── CHECKLIST.md                 # Stage-by-stage progress per product
├── PROPOSALS/
│   ├── TEMPLATE.md              # Template for new proposals
│   └── <product>/PROPOSAL.md    # One per product
├── POS_SYSTEMS/
│   ├── README.md                # Product list + the real repo layout
│   └── TEMPLATE_REUSE.md        # ← the scaffolding recipe. Read this first.
├── RESEARCH/                    # What competitors ship, and our gaps against it
├── INTEGRATIONS/                # Payment, SMS, hardware integrations
├── DESIGN_ASSETS/               # Branding, mockups, reference images
└── WEB_PLATFORMS/               # Out of scope — kept for reference only
```

**NOTE:** Focus is on **POS and desktop/mobile management systems** only. Web platforms are excluded (except dashboards that support mobile/desktop apps).

## Adding New Software

1. **Create a proposal** in `PROPOSALS/[software-name]/` using the template at `PROPOSALS/TEMPLATE.md`
2. **Update ROADMAP.md** with status and timeline
3. **Link related mockups** to `DESIGN_ASSETS/`
4. **Update this README** if adding new categories

## Current Status - POS & Desktop/Mobile Systems Only

| Software | Status | Category | Target | Type |
|----------|--------|----------|--------|------|
| Movie Box | 📋 Concept | Media / streaming | Q3 2026 | TV + mobile + desktop |
| School Management System | 📋 Concept | Education | Q4 2026 | POS + Admin |
| Campus Management System | 📋 Concept | Higher education | Q4 2026 | POS + Admin |
| Property Management System | 📋 Concept | Property Management | Q4 2026 | POS + Admin |
| Membership Management | 📋 Concept | Fitness/Clubs | Q4 2026 | POS + Admin |
| Restaurant Management System | 📋 Concept | Food Service | Q1 2027 | POS + Kitchen + Admin |

**Focused on:** Desktop (Windows/Linux), Mobile (iOS/Android), TV (Android TV)
**Excluded:** web-only platforms

### Deferred proposals

These were drafted before the scope narrowed to native apps. They are **not on the roadmap**
and are kept only so the thinking isn't lost: `PROPOSALS/rent-reminder/`,
`PROPOSALS/expense-tracker/`, `PROPOSALS/queue-management/`, `PROPOSALS/employee-leave/`.
Rent reminders are better absorbed into Property Management than shipped as a separate
web tool.

See **ROADMAP.md** for timelines and **PROPOSALS/<name>/PROPOSAL.md** for each spec.

**Before scaffolding any product, read [POS_SYSTEMS/TEMPLATE_REUSE.md](POS_SYSTEMS/TEMPLATE_REUSE.md).**
It is the recipe for inheriting the existing glass/liquid theme, cards and app skeleton, and it
corrects what the root README says about `shared/themes` (which nothing actually imports).

## What to build next

`RESEARCH/` holds a per-product comparison against the established software in
each category — table stakes, an honest inventory of what exists in the code
today, and a prioritised backlog. Start there rather than guessing at features.

## Quick Links

- [THEYE Main README](../README.md)
- [Product Roadmap](ROADMAP.md)
- [Proposal Template](PROPOSALS/TEMPLATE.md)
- [Competitor research](RESEARCH/README.md)
