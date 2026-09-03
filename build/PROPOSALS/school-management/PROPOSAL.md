# School Management System Proposal

**Status:** 📋 Concept  
**Created:** 2026-08-18  
**Last Updated:** 2026-08-18  
**Owner:** [To be assigned]

---

## Overview

### Name
Integrated School Management System (ISMS)

### Category
- [x] POS System (Retail/Inventory) - fee collection
- [x] Control Portal (Admin/Analytics)
- [x] Integration (API/Third-party)
- [ ] AI/Automation
- [x] Analytics/Reporting
- [ ] Other: **Education Management**

### Executive Summary
A comprehensive school management platform for primary and secondary schools. Handles student enrollment, fee collection and tracking, attendance, grades and academic records, staff management, timetable scheduling, and parent-teacher communication. Replaces manual enrollment books, paper attendance sheets, and disconnected fee ledgers with one integrated system.

---

## Problem Statement

### Current Gap
Most schools use:
- Paper enrollment books
- Manual attendance tracking (paper or chalkboard)
- Paper-based fee ledgers and receipts
- Spreadsheets for grades (if tracked digitally at all)
- Manual parent-teacher communication (in-person only)
- No visibility into fee arrears
- Manual report generation
- No student performance analytics

### Target Users
- Primary schools (100-1,000 students)
- Secondary schools (200-2,000 students)
- Private schools and academies
- Coaching centers and tuition centers
- Boarding schools

### Market Opportunity
- Every school needs management system
- Massive market: Thousands of schools in each country
- Recurring revenue: Monthly or annual software fee
- Strong switching costs: Data migration is difficult
- Upsell: Parent app, online admissions, curriculum planning
- Regulatory compliance: Government reports on enrollment, attendance

---

## Solution Design

### Core Features

1. **Student Management**
   - Student enrollment with photo
   - Personal information (name, DOB, parent contacts, emergency)
   - Class/form assignment
   - Academic history and progression
   - Document storage (birth certificate, medical records)
   - Bulk enrollment (import from CSV)
   - Student status (active, transferred, graduated, dropped)

2. **Fee Management & Collection (POS)**
   - Fee structure by grade/class
   - Fee components (tuition, sports, activities, meals, uniform)
   - Fee payment tracking (paid, partial, overdue)
   - Multiple payment methods (cash, mobile money, bank)
   - Receipt generation and printing
   - Payment history per student
   - Arrears tracking and aging report
   - Discount management (scholarship, sibling discount)
   - Refund tracking
   - Automatic fee reminder to parents

3. **Attendance Tracking**
   - Daily attendance by class
   - Quick marking (present/absent/late)
   - Bulk attendance import (if barcode card)
   - Attendance reports (by student, by class)
   - Alert for chronic absenteeism
   - Monthly attendance summary
   - Parent notification of absences

4. **Academic Management**
   - Grade/form management (P1-P6, S1-S6, etc.)
   - Subject setup and assignment to teachers
   - Class/section management
   - Exam/term management
   - Mark entry (by teacher for their subjects)
   - Grade calculation (automatic)
   - Report card generation (PDF)
   - Subject performance analytics
   - Student progression tracking

5. **Staff Management**
   - Staff records (teacher, admin, support)
   - Role and permission management
   - Class/subject assignments
   - Performance tracking
   - Shift/schedule management
   - Payroll integration (basic salary tracking)

6. **Timetable Management**
   - Create class timetables (period by period)
   - Teacher availability
   - Classroom allocation
   - View by class, teacher, or classroom
   - Exam timetable scheduling
   - Calendar integration

7. **Parent-Teacher Communication**
   - Parent portal (view child's attendance, grades, fees)
   - SMS notifications (attendance, grades, fee reminders)
   - In-app messaging (teacher-parent communication)
   - Parent meetings scheduling
   - Assignment/homework notifications

8. **Reports & Analytics**
   - Student enrollment trends
   - Fee collection status (paid vs. arrears)
   - Attendance statistics
   - Academic performance (by student, class, subject)
   - Teacher performance
   - Exam results analysis
   - Custom report generation

9. **Integrations**
   - SMS notifications (Africa's Talking)
   - Payment gateway (M-Pesa, Airtel, Paystack)
   - Printing (receipts, report cards)
   - Parent app (separate)

### Technical Stack

**For School Admin (Desktop/Tablet):**
- [x] Flutter (Windows/Linux for desktop, iOS/Android for tablets)
- [ ] Touchscreen optimized
- [ ] Barcode scanner (optional, for attendance)

**For Teacher App (Mobile):**
- [x] Flutter (iOS/Android)
- [ ] Simple interface for mark entry, attendance

**For Parent Portal:**
- [ ] Mobile app (Flutter) or web

**Database:**
- [x] Postgres (Neon) - student records, fees, grades

### Architecture

```
School Management System

Admin Desktop (Flutter)
├── Student enrollment & management
├── Fee collection (POS)
├── Attendance tracking
├── Grade management
├── Timetable
├── Staff management
└── Reports

Teacher Mobile App (Flutter)
├── Mark attendance
├── Enter grades
├── View class roster
├── Parent messaging
└── Assignment posting

Parent App (Flutter)
├── View child's grades
├── View attendance
├── View fee status
├── Parent-teacher messaging
└── Notifications

Backend APIs (Node.js)
├── Student management
├── Fee tracking
├── Attendance
├── Grades & reports
├── Payment processing
├── Notifications
└── Analytics
```

### White-Label & Customization

Each school can customize:
- School name and logo
- Academic structure (P1-P6, S1-S4, etc.)
- Fee components and amounts
- Subject structure
- Grading scale (A-F, 1-100, etc.)
- Report card format
- Communication preferences
- Holidays and term dates

---

## Implementation Plan

### Phase 1: Foundation (Weeks 1-3)
- **Deliverables:**
  - [ ] UI mockups (admin, teacher, parent)
  - [ ] Database schema
  - [ ] Fee calculation logic
  - [ ] Report templates
  - [ ] GitHub branch

### Phase 2: Development (Weeks 4-12)
- **Admin Desktop (Flutter):**
  - [ ] Student enrollment
  - [ ] Fee collection POS
  - [ ] Attendance tracking
  - [ ] Grade management
  - [ ] Timetable
  - [ ] Reports
  
- **Teacher Mobile App (Flutter):**
  - [ ] Mark attendance
  - [ ] Enter grades
  - [ ] Parent messaging
  
- **Parent App (Flutter):**
  - [ ] View grades
  - [ ] View attendance
  - [ ] View fees
  - [ ] Messaging

### Phase 3: Testing & Polish (Weeks 13-15)
- [ ] Multi-user testing (teachers, admin, parents)
- [ ] Data volume testing (1,000+ students)
- [ ] Report generation accuracy
- [ ] Payment integration testing
- [ ] Beta testing with school

### Phase 4: Launch (Week 16)
- [ ] Production deployment
- [ ] On-site training for staff
- [ ] Parent onboarding

### Dependencies

- [ ] Requires: Payment gateway, SMS gateway
- [ ] Blocks: None
- [ ] External: Payment and SMS APIs

---

## Acceptance Criteria

### Functional
- [ ] Can enroll students with all required info
- [ ] Fee collection POS working (multiple payment methods)
- [ ] Attendance marking daily, reports generated
- [ ] Teachers can enter grades, report cards generate
- [ ] Parent app shows accurate data (grades, attendance, fees)
- [ ] SMS notifications sending (absences, grades, fees)
- [ ] Arrears report showing students with overdue fees
- [ ] Monthly school reports on enrollment, fees, performance

### Non-Functional
- [ ] Performance: Admin dashboard < 2s, reports < 5s
- [ ] Reliability: 99.9% uptime (school operations critical)
- [ ] Scalability: 2,000+ students per school
- [ ] Data security: Encrypted passwords, secure parent access

### User Stories

**As a school admin,**  
**I want to see fee collection status immediately,**  
**So that I can follow up on arrears**

**As a teacher,**  
**I want to mark attendance quickly via mobile,**  
**So that I don't spend time on paper**

**As a parent,**  
**I want to see my child's grades and attendance,**  
**So that I can support their learning**

---

## Resource Requirements

### Team
- [ ] Flutter Developers: 2-3, 12 weeks (admin, teacher, parent apps)
- [ ] Backend Developer: 1, 12 weeks
- [ ] Designer: 80 hours
- [ ] QA: 2 weeks
- [ ] DevOps: Setup databases (3 days)

### Infrastructure
- [ ] Neon Postgres
- [ ] Payment gateway (M-Pesa, Paystack)
- [ ] SMS gateway (Africa's Talking, Twilio)
- [ ] Backup/disaster recovery

### Cost Estimate
- Development: $10,000-15,000
- Infrastructure/Hosting: $150-300/month
- Per-school onboarding: 1-2 days (training)
- Total Initial: $10,000-15,000

---

## Success Metrics

### Business Metrics
- [ ] Adoption: 30+ schools in first year
- [ ] Revenue per school: $500-2,000/month
- [ ] Total revenue: $4,000+/month

### Technical Metrics
- [ ] Admin dashboard uptime: 99.9%+
- [ ] Attendance marking speed: < 1 second per student
- [ ] Report generation: < 5 seconds
- [ ] Parent app adoption: 70%+ of parents
- [ ] SMS delivery: 99%+

---

## Risks & Mitigation

| Risk | Impact | Probability | Mitigation |
|------|--------|------------|-----------|
| Data migration from old system | High | High | Build migration tools, test data import thoroughly |
| Staff resistance to new system | Medium | Medium | Comprehensive training, on-site support first month |
| Regulatory requirements vary | Medium | Medium | Build flexible structure, support different grading systems |
| Parent adoption (digital literacy) | Medium | Medium | Simple UI, phone support, gradual rollout |

---

## Market Differentiation

### vs. Competitors (Eduwiser, Schoology, Managebac)
- **Affordable:** $500-2,000/month vs. $2,000-5,000+ for international
- **Local:** Built for East African context (mobile money, SMS-first)
- **Comprehensive:** Fee collection + academics + attendance (all-in-one)
- **Offline-capable:** Works without internet, syncs when online
- **Deployable:** Can run on school's own server or cloud

---

## How it is arranged

The sidebar is in sections — **Academic**, **Finance**, **Operations** — with
the Dashboard above the first heading. The whole Operations section disappears
for a class teacher rather than leaving a heading with nothing under it.

- A **dashboard** of the three things a head teacher is answerable for: who is
  here, what has been marked, what has been paid. Classes with nothing marked
  this term are named, because they are invisible until the week report cards
  are due and by then the marks are a fortnight of evenings away.
- The **register is a register**: one line per pupil carrying admission number,
  **Learner Identification Number**, class, gender, guardian, and the fee
  balance — coloured, because it is the one somebody is standing at the desk
  about. Withdrawing a pupil takes them off the list and **keeps the record**:
  a child who leaves in P4 has three years of receipts against their name.
- **Marks entry is a spreadsheet, not a dialog per mark.** Forty pupils by
  eight subjects is three hundred and twenty dialogs, which is why marks stayed
  in a book. Every cell is a field, the row total adds up as it is typed, the
  grade shows under each mark, and one Save writes the lot in a single
  transaction — one bad cell writes none of it.
- **Results and ranking** places the class subject by subject with the class
  mean in the banner. Ordered by average and shown by total, because they have
  not all sat the same number of subjects; ties share a position.
- **Report cards** generate one at a time, for a class, or for the whole school
  in one batch, and the card is previewed as paper before any of it prints.
  Pupils with no marks are skipped and counted, never invented.

## Sign-Off

- **Proposed by:** User / agroffarm@gmail.com
- **Approved by:** [Pending]
- **Date:** 2026-08-18

---

## Notes

**Massive market:** Every school needs management. Thousands of schools in East Africa. Growing digital adoption post-COVID.

**Sticky product:** Once data is in system, switching is expensive. High retention.

**Regulatory advantage:** Government reporting requirements = compliance tool = recurring revenue.

**Expansion:** Post-launch, add features like online admissions, curriculum planning, parent-teacher conference scheduling, student learning portal.

