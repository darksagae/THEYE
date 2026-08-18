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

| Software | Status | Stack | Platforms | ETA | Owner |
|----------|--------|-------|-----------|-----|-------|
| Movie Box (media app, **not** a POS) | 📋 | Flutter | Android TV, iOS, Windows, Linux | Q3 2026 | [Pending] |
| School Management System | 📋 | Flutter | Win/Linux/Mobile | Q4 2026 | [Pending] |
| Property Management System | 📋 | Flutter | Win/Linux/Mobile | Q4 2026 | [Pending] |
| Membership Management | 📋 | Flutter | Win/Linux/Mobile | Q4 2026 | [Pending] |
| Restaurant Management System | 📋 | Flutter | Win/Linux/Mobile | Q1 2027 | [Pending] |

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

**Last Updated:** 2026-08-18
**Maintainer:** TBD
