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
| School Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 14 tests. Fee desk, students, attendance |
| Property Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 13 tests. Rent desk, properties, maintenance |
| Membership Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 13 tests. Front desk, members, renewals |
| Restaurant Management | 🧪 | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ | 19 tests. Terminal, kitchen display, menu |

**Shared foundation** (both packages analyse clean):

| Package | Tests | What it holds |
|---|---|---|
| `shared/theye_ui` | 12 | Glass/liquid theme, 20 widgets, CompanyLogo |
| `shared/theye_pos` | 20 | Profile, storage, sign-in, sidebar shell, audit, ledger |

Every product above analyses with **0 errors and 0 warnings** and builds a Linux
release. What is left before Launch is real-hardware use: a till on a counter, a
TV with a remote, and a first client's data.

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
**Last Updated:** 2026-08-18
