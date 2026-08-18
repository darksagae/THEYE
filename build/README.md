# THEYE Build Pipeline

This directory contains the planning, specifications, and roadmap for software and features to be added to the THEYE product suite.

## Structure

```
build/
├── README.md                    # This file
├── ROADMAP.md                   # Master roadmap of planned software
├── PROPOSALS/                   # Feature & software proposals
│   ├── TEMPLATE.md             # Template for new proposals
│   └── [software-name]/        # Proposal directory per software
├── POS_SYSTEMS/                # Planned POS & retail/service systems
├── DESIGN_ASSETS/              # Branding, mockups, reference images
└── NOTES/                       # Implementation notes & research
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
| Movie Box | 📋 Concept | Cinema Ticketing | Q3 2026 | POS |
| School Management System | 📋 Concept | Education | Q4 2026 | POS + Admin |
| Property Management System | 📋 Concept | Property Management | Q4 2026 | POS + Admin |
| Membership Management | 📋 Concept | Fitness/Clubs | Q4 2026 | POS + Admin |
| Restaurant Management System | 📋 Concept | Food Service | Q1 2027 | POS + Kitchen + Admin |

**Focused on:** Desktop (Windows/Linux) + Mobile (iOS/Android) + Analytics/Admin dashboards  
**Excluded:** Web-only platforms (use native apps instead)

See **ROADMAP.md** for detailed timelines and specifications. View individual proposals in **PROPOSALS/[software-name]/PROPOSAL.md**.

## Quick Links

- [THEYE Main README](../README.md)
- [Product Roadmap](ROADMAP.md)
- [Proposal Template](PROPOSALS/TEMPLATE.md)
