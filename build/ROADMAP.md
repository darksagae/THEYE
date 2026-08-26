# THEYE Product Roadmap

Master timeline and specifications for software and features in development.

## Legend

| Status | Definition |
|--------|-----------|
| 📋 Concept | Initial idea, gathering requirements |
| 🔨 In Progress | Active development |
| 🧪 Beta | Ready for testing with select users |
| ✅ Shipped | Live and available |

## Planned Software by Category

### Point-of-Sale & Management Systems (Desktop/Mobile/Admin)

**Current THEYE Products (Retail/Inventory):**
- ✅ Car Sales System (dealer inventory + sales)
- ✅ Agri POS (agricultural produce)
- ✅ Pharma POS (pharmacy with expiry tracking)
- ✅ Supermarket POS (barcode-first retail)
- ✅ Produce System (farm/market inventory & truck ledgers)

**Planned Additions - FOCUSED ON POS & MANAGEMENT SYSTEMS:**

| Software | Status | Stack | Platforms | Notes |
|----------|--------|-------|-----------|-------|
| Movie Box (media app, **not** a POS) | 🧪 Beta | Flutter | Android TV, iOS, Windows, Linux | Built. Apple TV not possible in Flutter |
| School Management | 🧪 Beta | Flutter | Windows, Linux | Built. **Primary only** — secondary split out, see RESEARCH/uganda-secondary.md |
| Secondary Management | 🧪 Beta | Flutter | Windows, Linux | Built. O-level and A-level together, both mid-reform |
| Campus Management | 🧪 Beta | Flutter | Windows, Linux | Built. Universities — assessment split, progression, retake rules, intakes and award levels, see RESEARCH/uganda-university.md |
| Property Management | 🧪 Beta | Flutter | Windows, Linux | Built |
| Membership Management | 🧪 Beta | Flutter | Windows, Linux | Built |
| Restaurant Management | 🧪 Beta | Flutter | Windows, Linux | Built. Kitchen display included |
| Social Manager (**not** a till — needs a server) | 🔨 In Progress | Flutter + Cloudflare Worker | Windows, Linux | Phases 1–2 built, 112 tests. Facebook Pages and Instagram publish on a one-minute cron; YouTube and TikTok are still hand-off. **Never run against real Cloudflare or real Meta** — proved end to end against a fake Graph API. See RESEARCH/social-platforms.md |

All eight are registered in `.github/workflows/build-windows.yml`,
`scripts/build_linux_releases.sh` and the store listing. See
`POS_SYSTEMS/TEMPLATE_REUSE.md` for how they share the template.

**Note:** All systems include desktop POS + mobile apps + admin dashboards (not standalone web platforms)

### Integrations & APIs (Critical for POS)

Current:
- ✅ Neon Postgres (multi-tenant database)
- ✅ Vercel (web dashboards/control portals)
- ✅ Cloudflare (DNS)

Planned integrations:
| Integration | Status | Type | Purpose | ETA | Used By |
|-------------|--------|------|---------|-----|---------|
| Payment Gateways | 📋 | API | Stripe, Paystack, Flutterwave, M-Pesa | Q3 2026 | All POS systems |
| SMS/WhatsApp | 📋 | API | Africa's Talking, Twilio for notifications | Q3 2026 | All systems |
| Thermal Printers | 📋 | Hardware | Receipt printing | Q3 2026 | Restaurant, School, Property, Membership |
| Barcode Scanners | 📋 | Hardware | Inventory, attendance scanning | Q4 2026 | School, Restaurant, Membership |
| Cash Registers | 📋 | Hardware | Hardware integration for POS | Q3 2026 | All POS systems |
| Meta Graph API v25.0 | 🔨 | OAuth | Facebook Pages + Instagram publishing. Built, untested against the real API. Insights still to come | Q4 2026 | Social Manager |
| YouTube Data API | 📋 | OAuth | Video upload and analytics | Q4 2026 | Social Manager |
| TikTok Content Posting API | 📋 | OAuth | Video publishing — **gated on TikTok audit** | Q4 2026 | Social Manager |
| Cloudflare Workers + R2 + D1 | 🔨 | Infra | Scheduling worker, public media host, job queue. Built as `social_worker/`; never deployed | Q4 2026 | Social Manager |

### Analytics & Reporting

Planned:
| Feature | Status | Type | Purpose | ETA | Owner |
|---------|--------|------|---------|-----|-------|
| [To add] | 📋 | - | - | - | - |

### AI & Automation

Planned:
| Feature | Status | Type | Purpose | ETA | Owner |
|---------|--------|------|---------|-----|-------|
| [To add] | 📋 | - | - | - | - |

## Development Phases

### Phase 1: Foundation (Current)
- [Status TBD]

### Phase 2: Expansion
- Target: Q4 2026
- [Details TBD]

### Phase 3: Advanced Features
- Target: 2027
- [Details TBD]

## Notes

- All new software must follow THEYE's white-label, customizable model
- Cloud deployments use Neon Postgres with per-client database provisioning
- Web platforms deploy to Vercel and use custom domains
- Desktop apps package via GitHub Actions (Windows) and manual build (Linux)

---

**Last Updated:** 2026-08-26
**Maintainer:** TBD

## Excel companions

`excel_pos/` — eight Excel/VBA front-ends onto the same SQLite databases the
desktop apps use. The three school ones (School, Secondary, Campus) are built
around bulk mark entry, and post fee payments to the same double-entry books.
Two committed check tools stand in for the Excel nobody has here: one static,
one that compiles every SQL statement against the real schema. See
`excel_pos/README.md`.
