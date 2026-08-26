# Build Pipeline Checklist

Track the progress of proposed software and features through each stage of development.

## Stages Overview

1. **📋 Concept** → Initial idea, proposal drafted
2. **🔍 Review** → Proposal reviewed and approved by leadership
3. **🎨 Design** → Mockups, wireframes, and UX finalized
4. **🔨 Development** → Active coding and implementation
5. **🧪 Testing** → Internal testing, bug fixes, QA
6. **📚 Documentation** → API docs, user guides, deployment docs
7. **✅ Launch** → Released to production/marketplace
8. **📈 Post-Launch** → Monitoring, support, and iterations

---

## Current Projects

### POS Systems - Development Pipeline (August 2026)

| Software | Status | Concept | Design | Dev | Testing | Docs | Launch | Notes |
|----------|--------|---------|--------|-----|---------|------|--------|-------|
| Movie Box | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 54 tests. TMDB metadata + Internet Archive catalogue. Not yet run on real TV hardware |
| School Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 53 tests. **Primary only.** Dashboard, register with LIN and fee balances, grid marks entry, class ranking with the mean, single/class/school report cards with preview, timetable |
| Secondary Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 54 tests. O-level and A-level in one school. Marks per paper, Result 1/2, UACE points, timetable as a table, optional photos. Dashboard, learner files with LIN, Exams tab holding marks/results/ranking, grid marks entry, bulk report cards by class or school |
| Campus Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 62 tests. Universities. Coursework/exam split, progression with reasons, retake caps, intakes and study modes, unclassified higher degrees, transcripts |
| Property Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 31 tests. Rent desk, properties, maintenance, late fees, rent roll + owner statements |
| Membership Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 28 tests. Front desk, members, renewals, holds, at-risk retention |
| Restaurant Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 34 tests. Terminal, kitchen display, menu, split/merge bills, 86 |
| Social Manager | 🔨 | ✅ | ✅ | 🔄 | ✅ | ✅ | ❌ | 32 tests. **Phase 1 of five.** Composer with per-platform captions and live counters, calendar, media library, queue, connections. Validates against what each platform will actually accept — Instagram's JPEG-only 4:5–1.91:1 rule, the caption limits, rolling daily caps. **Nothing publishes yet:** the hosted worker is phase 2, and TikTok publishing stays blocked on TikTok's audit regardless |

**Shared foundation** (both packages analyse clean):

| Package | Tests | What it holds |
|---|---|---|
| `shared/theye_ui` | 12 | Glass/liquid theme, 20 widgets, CompanyLogo |
| `shared/theye_pos` | 20 | Profile, storage, sign-in, sidebar shell, audit, ledger |

Every product above analyses with **0 errors, 0 warnings and 0 infos** and
builds a Linux release, as do both shared packages. Social Manager is the one
entry that is not a till: it needs a hosted worker, so it cannot meet the
offline-first bar the others are held to, and phase 1 ships without that worker
— it plans and validates, it does not publish. Feature coverage against the
established software in each category is tracked in
[RESEARCH/](RESEARCH/README.md) — the top two gaps per product have been built;
the rest of each backlog is written down there rather than half-started.

What is left before Launch is real-hardware use: a till on a counter, a TV with
a remote, and a first client's data.

---

## Template: Adding a New Project

When you create a proposal in `PROPOSALS/[software-name]/PROPOSAL.md`:

1. Add a row to the table above
2. Check off ✅ for "Concept" stage
3. Move the status badge as work progresses
4. Update notes with blockers or key decisions
5. Link to the proposal document

### Status Badges

- ✅ = Complete
- 🔄 = In Progress
- ❌ = Not Started
- ⚠️  = Blocked/On Hold
- 🔴 = Critical Issue

---

## Approval Process

### Stage 1: Concept Review
- [ ] Proposal template filled out completely
- [ ] Business case clear (problem, market, ROI)
- [ ] Technical feasibility assessed
- [ ] Resource requirements estimated
- [ ] Risk mitigation strategies outlined

**Approval required from:** Product Lead, CTO

### Stage 2: Design Review
- [ ] Mockups/wireframes created
- [ ] User flows documented
- [ ] Design aligns with THEYE guidelines
- [ ] Accessibility requirements met
- [ ] White-label customization plan finalized

**Approval required from:** Design Lead, Product Lead

### Stage 3: Development Approval
- [ ] Architecture design document reviewed
- [ ] Technical stack confirmed
- [ ] Deployment plan documented
- [ ] Security review completed
- [ ] Resources allocated and scheduled

**Approval required from:** CTO, Engineering Lead

### Stage 4: Launch Readiness
- [ ] All acceptance criteria met
- [ ] Test coverage >= 80%
- [ ] Performance benchmarks hit
- [ ] Documentation complete
- [ ] Support team trained
- [ ] Monitoring/alerts configured

**Approval required from:** QA Lead, Product Lead, Ops

---

## Key Dates & Milestones

| Milestone | Date | Status |
|-----------|------|--------|
| Build folder created | 2026-08-18 | ✅ |
| [Q3 Planning] | 2026-08-31 | ⏳ |
| [Q4 Planning] | 2026-10-31 | - |

---

## Quick Links

- [Proposal Template](PROPOSALS/TEMPLATE.md)
- [Roadmap](ROADMAP.md)
- [Competitor research](RESEARCH/README.md)
- [Design Assets](DESIGN_ASSETS/README.md)
- [POS Systems Guide](POS_SYSTEMS/README.md)
- [Web Platforms Guide](WEB_PLATFORMS/README.md)
- [Integrations Guide](INTEGRATIONS/README.md)

---

**Maintained by:** [TBD]  
**Last Updated:** 2026-08-26
