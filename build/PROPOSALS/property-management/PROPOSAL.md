# Property Management Software Proposal

**Status:** 📋 Concept  
**Created:** 2026-08-18  
**Last Updated:** 2026-08-18  
**Owner:** [To be assigned]

---

## Overview

### Name
Property Management System (PMS)

### Category
- [x] POS System (Retail/Inventory)
- [ ] Web Platform (Customer-facing)
- [ ] Control Portal (Admin/Analytics)
- [ ] Integration (API/Third-party)
- [ ] AI/Automation
- [ ] Analytics/Reporting
- [ ] Other: **Business Software**

### Executive Summary
A comprehensive property management solution for landlords and property managers to track multiple properties, tenants, rent collection, and maintenance requests. The system charges based on the number of properties being managed, making it scalable for both individual landlords and large property management companies.

---

## Problem Statement

### Current Gap
Landlords and property managers currently use:
- Spreadsheets for tenant records
- WhatsApp/email for maintenance requests
- Manual rent tracking and follow-ups
- No centralized system for managing multiple properties
- Difficulty tracking maintenance costs and schedules

### Target Users
- [ ] THEYE Customers (buyers of software) ✅
- [ ] End Users (property managers, landlords, staff)
- [ ] Administrators (company owners, accountants)

### Market Opportunity
- Growing demand for property management solutions in Uganda and across Africa
- Thousands of small/medium landlords managing 2-50 properties each
- Subscription model (charge per property managed) = recurring revenue
- Market size: Commercial and residential property management across the continent

---

## Solution Design

### Core Features

1. **Multi-Property Dashboard**
   - Overview of all managed properties
   - Status indicators (occupied, vacant, maintenance)
   - Quick access to key metrics

2. **Tenant Management**
   - Tenant profiles (contact, lease dates, payment history)
   - Lease document storage and renewal tracking
   - Emergency contact information
   - Document uploads (ID, lease agreement, etc.)

3. **Rent & Payment Tracking**
   - Monthly rent due dates
   - Payment recording (cash, mobile money, bank transfer)
   - Late payment alerts and reminders
   - Payment history and receipts
   - Generate tenant invoices

4. **Maintenance & Repairs**
   - Tenants submit maintenance requests (mobile app / web)
   - Priority levels (urgent, standard, low)
   - Assignment to maintenance staff
   - Completion tracking and photo documentation
   - Cost recording and vendor management

5. **Expense Tracking**
   - Record property expenses (utilities, repairs, staff, taxes)
   - Monthly/annual expense reports
   - Category breakdown (maintenance, cleaning, upgrades)
   - ROI calculation per property

6. **Reporting & Analytics**
   - Monthly rent collection reports
   - Occupancy rates and vacancy analysis
   - Expense summaries by property
   - Income vs. expense comparisons
   - Export to PDF/Excel for accounting

7. **Notifications & Reminders**
   - Rent payment reminders (to tenants)
   - Late payment alerts (to manager)
   - Maintenance request notifications
   - Lease renewal reminders

### Technical Stack

**For Desktop/Mobile Apps:**
- [x] Flutter (Desktop: Windows/Linux, Mobile: Android/iOS)
- Priority: Desktop first (property managers use laptops), mobile for field maintenance staff

**For Web Platform:**
- [x] Next.js + Vercel
- [x] Database: Postgres (Neon) with per-client tenant database
- [ ] Payment integration: Stripe/Flutterwave for online rent collection

**Integrations:**
- Mobile money APIs (MTN, Airtel, Equity)
- SMS/Email notifications
- PDF export libraries

### Architecture

```
Property Management System

Desktop App (Windows/Linux - Flutter)
├── Property dashboard
├── Tenant management
├── Rent tracking
├── Maintenance tickets
└── Reports

Mobile App (Android/iOS - Flutter)
├── Tenant portal (request maintenance)
├── Staff app (view/update maintenance)
└── Notifications

Web Platform (Next.js)
├── Customer account creation & login
├── Full management interface
├── Report generation & export
├── Payment processing
└── Tenant notifications
```

### White-Label & Customization

Each property management company can customize:
- Company branding (logo, colors, name)
- Invoice templates (company letterhead, bank details)
- Custom form fields (pet policy, parking rules, etc.)
- Email templates for notifications
- Maintenance categories and priorities
- Reporting templates

---

## Implementation Plan

### Phase 1: Foundation (Weeks 1-4)
- **Deliverables:**
  - [ ] Requirement specification completed
  - [ ] UI/UX mockups (desktop + mobile + web)
  - [ ] Database schema finalized
  - [ ] Setup questionnaire questions defined
  - [ ] GitHub branch created

### Phase 2: Development (Weeks 5-12)
- **Desktop App (Flutter):**
  - [ ] Dashboard and property overview
  - [ ] Tenant management module
  - [ ] Rent tracking and payment recording
  - [ ] Reports generation
  
- **Mobile App (Flutter):**
  - [ ] Tenant portal (maintenance requests)
  - [ ] Staff app (view/update maintenance)
  
- **Web Platform (Next.js):**
  - [ ] Customer authentication
  - [ ] Full dashboard
  - [ ] Report export (PDF/Excel)

### Phase 3: Testing & Polish (Weeks 13-16)
- [ ] QA testing across all platforms
- [ ] Performance optimization
- [ ] Security audit
- [ ] Documentation complete
- [ ] Beta user testing

### Phase 4: Launch (Week 17)
- [ ] Deploy to production
- [ ] Add to software.7void.uk store
- [ ] Create setup wizard
- [ ] Support documentation

### Dependencies

- [ ] Requires: Core THEYE infrastructure (Neon, Vercel, access_portal)
- [ ] Blocks: None currently
- [ ] External: Mobile money API access (MTN, Airtel), payment gateway

---

## Acceptance Criteria

### Functional
- [ ] Can add/edit/delete properties and tenant records
- [ ] Rent payment recording and tracking working
- [ ] Maintenance request workflow complete (submit → assign → complete)
- [ ] Reports generate and export to PDF/Excel
- [ ] Multi-property dashboard shows all properties with status
- [ ] Notifications send via email and SMS
- [ ] Setup questionnaire fully configures the system
- [ ] Offline mode works on desktop (sync when online)

### Non-Functional
- [ ] Performance: Page loads < 2s, reports generate < 5s
- [ ] Security: Encrypted password storage, HTTPS only, RBAC
- [ ] Accessibility: WCAG 2.1 AA compliance
- [ ] Cross-platform: Tested on Windows 10+, Linux, Android 10+, iOS 13+

### User Stories

**As a landlord,**  
**I want to see all my properties and their status in one dashboard,**  
**So that I can manage everything from one place**

**As a property manager,**  
**I want to receive rent payment notifications and late payment alerts,**  
**So that I can follow up on outstanding payments**

**As a tenant,**  
**I want to submit maintenance requests through the app,**  
**So that I don't have to call or WhatsApp the manager**

**As a manager,**  
**I want to generate monthly reports showing income and expenses,**  
**So that I can provide accurate statements to property owners**

---

## Resource Requirements

### Team
- [ ] Flutter Developer(s): 2 developers, 12 weeks
- [ ] Next.js Developer(s): 1 developer, 8 weeks
- [ ] Designer: 80 hours (mockups + UI)
- [ ] QA/Testing: 4 weeks
- [ ] DevOps/Infrastructure: Setup Neon database (2 days)

### Infrastructure
- [ ] Neon Postgres (multi-tenant setup)
- [ ] Vercel project for web platform
- [ ] New domain (e.g., property.7void.uk)
- [ ] Mobile money API credentials (MTN, Airtel)

### Cost Estimate
- Development: $8,000-12,000
- Infrastructure/Hosting: $200/month (Vercel + Neon)
- Mobile money APIs: Variable (per transaction)
- Total Initial: $8,000-12,000

---

## Risks & Mitigation

| Risk | Impact | Probability | Mitigation |
|------|--------|------------|-----------|
| Mobile money API integration delays | High | Medium | Start with bank transfer + cash, add mobile money in Phase 2 |
| Complex multi-tenant database setup | Medium | Medium | Reuse access_portal patterns for Neon isolation |
| Maintenance workflow complexity | Medium | Low | Start with basic workflow, add priorities in Phase 2 |
| User adoption (landlords tech-savvy) | Medium | Medium | Include video tutorials, email support, simple UX |

---

## Success Metrics

### Business Metrics
- [ ] Adoption: 50+ property management companies in first 6 months
- [ ] Customer satisfaction: 4.5+ rating
- [ ] Revenue: $2,000+/month from subscriptions

### Technical Metrics
- [ ] Performance: 95th percentile < 2s load time
- [ ] Uptime: 99.9% SLA
- [ ] Test coverage: 80%+
- [ ] Mobile money success rate: 99%+

---

## Links & References

- **Mockups:** [To be created in DESIGN_ASSETS/]
- **Competitor Research:** [Property Boss, BuildPass, Zameen]
- **Related Proposals:** [Expense Tracker]
- **GitHub Issues:** [To be created]

---

## Sign-Off

- **Proposed by:** User / agroffarm@gmail.com
- **Approved by:** [Pending]
- **Date:** 2026-08-18

---

## Notes

Market opportunity: Property management is a critical pain point in East Africa. Many landlords are moving digital but lack local solutions tailored to their workflows (mobile money, local payment methods, local regulations).

