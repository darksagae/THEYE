# Rent Reminder System Proposal

**Status:** 📋 Concept  
**Created:** 2026-08-18  
**Last Updated:** 2026-08-18  
**Owner:** [To be assigned]

---

## Overview

### Name
Automated Rent Reminder System (ARRS)

### Category
- [ ] POS System (Retail/Inventory)
- [x] Web Platform (Customer-facing)
- [ ] Control Portal (Admin/Analytics)
- [x] Integration (API/Third-party)
- [x] AI/Automation
- [ ] Analytics/Reporting
- [ ] Other: **Property Management Automation**

### Executive Summary
A focused, lightweight automation tool that sends automatic SMS/WhatsApp reminders to tenants when rent is approaching, due, or overdue. Landlords and property managers pay a monthly subscription fee instead of manually chasing tenants. The system reduces payment delays, improves cash flow, and eliminates the need for repetitive manual follow-ups.

This can be a **standalone product** or a **module within Property Management System**.

---

## Problem Statement

### Current Gap
Current manual process:
- Landlord manually sends WhatsApp/SMS reminders (30 days before, on due date, after overdue)
- Time-consuming and inconsistent
- Easy to forget or miss reminders
- No visibility into which reminders were sent
- Some tenants ignore manual reminders
- Landlords waste 2-5 hours/month on reminders per property

### Target Users
- Individual landlords (1-10 properties)
- Property managers (managing multiple properties)
- Real estate agencies

### Market Opportunity
- Simple, focused tool with high adoption (very specific pain point)
- Recurring revenue model (monthly subscription)
- Low development cost, high margins
- Can upsell to full Property Management System later
- Works with existing tenant databases

---

## Solution Design

### Core Features

1. **Automated Reminder Schedule**
   - 30 days before due date: "Rent due on [date]"
   - 7 days before: "Reminder: Rent due in 1 week"
   - On due date: "Rent is due today"
   - 3 days after due: "Rent is 3 days overdue"
   - 7 days after due: "Rent is 1 week overdue"
   - 14 days after due: "Rent is 2 weeks overdue - please contact us"
   - Customizable schedule per landlord

2. **Multiple Notification Channels**
   - SMS (primary for all)
   - WhatsApp (where available)
   - Email (fallback)
   - In-app notification (if tenant has app)

3. **Tenant Management**
   - Upload tenant list (CSV import)
   - Add/edit tenant phone numbers
   - Pause/resume reminders for specific tenant
   - Bulk operations (add 10 tenants at once)

4. **Property & Rent Details**
   - Set rent due date per property
   - Amount (included in reminder for clarity)
   - Payment methods accepted (bank, mobile money, cash)
   - Payment instructions (account number, M-Pesa code, etc.)

5. **Dashboard**
   - View all reminders sent
   - Track which tenants received which reminders
   - Mark rent as paid (stops reminders)
   - Delivery status (sent, delivered, failed)
   - Monthly summary (how many reminders sent, success rate)

6. **Customization**
   - Customize reminder messages (include property address, amount, due date)
   - Set preferred languages (English, Swahili, etc.)
   - Logo/branding in email
   - Payment instructions in messages

7. **Payment Tracking (Optional)**
   - Log when rent is paid
   - Stop auto-reminders once paid
   - Track payment history per tenant

### Technical Stack

**For Web Dashboard:**
- [x] Next.js + React + TypeScript
- [x] Vercel hosting
- [x] Postgres (Neon) for storing reminders

**For SMS/WhatsApp:**
- [ ] Twilio or Africa's Talking
- [ ] Cron jobs for scheduled reminders
- [ ] Message queue (Redis) for reliability

**Integrations:**
- SMS gateway (Twilio, Africa's Talking, Liquid Intelligent)
- WhatsApp Business API
- Email service (SendGrid)

### Architecture

```
Rent Reminder System

Web Dashboard (Next.js)
├── Tenant upload/management
├── Reminder schedule configuration
├── Property & rent details
├── Reminder history
├── Payment tracking
└── Settings & customization

Backend APIs (Node.js + Cron)
├── Scheduled reminder sending
├── SMS/WhatsApp integration
├── Email sending
├── Delivery tracking
└── Analytics

Database (Postgres)
├── Tenants
├── Properties
├── Reminders sent
├── Payment status
└── Delivery logs
```

### White-Label & Customization

Each customer can:
- Customize reminder messages (include property name, address, amount)
- Choose reminder frequency
- Select notification channels (SMS, WhatsApp, email)
- Add payment instructions
- Set preferred language

---

## Implementation Plan

### Phase 1: Foundation (Weeks 1-2)
- **Deliverables:**
  - [ ] UI mockups (simple, focused design)
  - [ ] Database schema
  - [ ] SMS gateway selection and testing
  - [ ] Cron job architecture
  - [ ] GitHub branch

### Phase 2: Development (Weeks 3-5)
- **Web Dashboard (Next.js):**
  - [ ] Tenant CSV import
  - [ ] Property & rent configuration
  - [ ] Reminder schedule settings
  - [ ] Reminder history view
  - [ ] Payment tracking
  
- **Backend:**
  - [ ] Scheduled reminder sending (cron jobs)
  - [ ] SMS/WhatsApp integration
  - [ ] Delivery tracking
  - [ ] Error handling and retry logic

### Phase 3: Testing & Polish (Weeks 6-7)
- [ ] SMS delivery testing (all providers)
- [ ] Cron job reliability testing
- [ ] Edge cases (timezone, daylight saving)
- [ ] Beta user testing

### Phase 4: Launch (Week 8)
- [ ] Production deployment
- [ ] Add to software.7void.uk
- [ ] Documentation and tutorials

### Dependencies

- [ ] Requires: SMS gateway setup (Twilio or Africa's Talking)
- [ ] Blocks: None
- [ ] External: SMS provider API

---

## Acceptance Criteria

### Functional
- [ ] Can upload tenant list (CSV)
- [ ] Can configure rent due dates and amounts per property
- [ ] Can set custom reminder schedule
- [ ] Reminders send automatically on schedule
- [ ] SMS delivery confirmed via gateway
- [ ] Dashboard shows reminder history with delivery status
- [ ] Can mark rent as paid and stop reminders
- [ ] Customizable message templates

### Non-Functional
- [ ] Performance: Dashboard loads < 1s
- [ ] Reliability: 99.9% SMS delivery rate (or fallback to WhatsApp)
- [ ] Cron job accuracy: Reminders send within 5 minutes of scheduled time
- [ ] Scalability: 10,000+ reminders per day

### User Stories

**As a landlord,**  
**I want automatic reminders sent to tenants,**  
**So that I don't have to manually chase everyone every month**

**As a property manager,**  
**I want to see a history of all reminders sent,**  
**So that I can track communication with tenants**

**As a landlord,**  
**I want to mark rent as paid and stop the reminders,**  
**So that tenants don't receive duplicate notifications**

---

## Resource Requirements

### Team
- [ ] Next.js Developer: 1, 5 weeks
- [ ] Backend/Node.js Developer: 1, 5 weeks
- [ ] Designer: 30 hours (simple, focused design)
- [ ] QA: 1 week
- [ ] DevOps: Setup cron infrastructure (2 days)

### Infrastructure
- [ ] Neon Postgres
- [ ] Vercel for web dashboard
- [ ] SMS gateway provider (Twilio or Africa's Talking)
- [ ] Message queue if using Redis (optional)

### Cost Estimate
- Development: $3,000-5,000
- Infrastructure/Hosting: $100-200/month (Vercel + Neon + SMS provider)
- SMS delivery: $0.01-0.05 per SMS (variable by volume)
- Total Initial: $3,000-5,000

---

## Risks & Mitigation

| Risk | Impact | Probability | Mitigation |
|------|--------|------------|-----------|
| SMS delivery failures | High | Low | WhatsApp fallback, email fallback, retry logic |
| Timezone/scheduling issues | Medium | Medium | Test with multiple timezones, use UTC internally |
| Tenant phone number changes | Medium | High | Let landlord update easily, handle invalid numbers |
| SMS provider rate limits | Medium | Low | Queue messages, distribute across time |

---

## Success Metrics

### Business Metrics
- [ ] Adoption: 500+ landlords in first 6 months
- [ ] Churn rate: < 3%/month
- [ ] Revenue: $2,000+/month
- [ ] Customer satisfaction: 4.5+ rating

### Technical Metrics
- [ ] SMS delivery rate: 98%+
- [ ] Cron job reliability: 99.9%+
- [ ] Dashboard uptime: 99.9%
- [ ] Support ticket response: < 2 hours

---

## Links & References

- **Mockups:** [To be created]
- **SMS Providers:** [Twilio, Africa's Talking, Liquid Intelligent]
- **Related Proposals:** [Property Management System (broader tool), Membership Management (similar reminder logic)]
- **GitHub Issues:** [To be created]

---

## Sign-Off

- **Proposed by:** User / agroffarm@gmail.com
- **Approved by:** [Pending]
- **Date:** 2026-08-18

---

## Notes

**Low complexity, high impact:** This is a focused tool that solves one problem very well. Easier to build than full Property Management System but addresses immediate landlord pain point.

**Upsell opportunity:** Start with Rent Reminder System, then upsell to full Property Management System when landlord is ready for more features.

**Recurring revenue:** Monthly subscription means predictable, scalable revenue per customer.

