# Property Management — what the market ships

Sources: [TenantCloud, "Features of property management
software"](https://www.tenantcloud.com/property-management/features-of-property-management-software)
· [Buildium](https://www.buildium.com/) · [Hemlane](https://www.hemlane.com/)

## Table stakes

| Feature | Have it? |
|---|---|
| Property, unit and lease records | **Yes** |
| Rent collection and receipting | **Yes** |
| Arrears tracking | **Yes** |
| Maintenance work orders | **Yes** (tickets; no vendor) |
| **Automated late fees** | **Yes** — built |
| **Rent roll** | **Yes** — built |
| **Owner statements** | **Yes** — built |
| Tenant screening | No |
| Vendor tracking on work orders | No |
| Lease expiry and renewal reminders | No |
| Owner / tenant portals | No |

The distinction that runs through all three sources: a landlord managing their
own building needs rent and repairs, while a **managing agent** needs the
reporting — rent roll and owner statements — because those are the documents
they hand to the owner every month. The agent is the customer who pays for
software.

## Where we stand

`property_manager/` today:

| | |
|---|---|
| Screens | Rent desk, Properties, Maintenance, Books, Audit, Staff, Settings |
| Tables | `properties`, `units`, `tenants`, `leases`, `rent_charges`, `rent_payments`, `maintenance_tickets` |

`rent_charges` carries a `period` and an `amount`, and `rent_payments` settles
against a lease, so arrears already fall out of the difference. That is exactly
the shape a late fee needs: another charge on the same lease, in the same
period, raised by a rule instead of by hand.

`maintenance_tickets` tracks summary, priority, status and cost but has no
vendor — so "who fixed it and what do we owe them" is not answerable.

Bank transfers now book to the bank account rather than the cash drawer, which
matters more here than anywhere else in the suite: rent is usually transferred,
and a drawer that expected notes never handed over will not reconcile.

## Backlog

**1. Automated late fees** — **built**
A per-property rule — grace days, then a fixed amount or a percentage, once or
per period. Raised as an ordinary `rent_charge` so it flows through arrears and
the ledger with no special case, and visible before it is applied so nobody is
surprised by a charge the software invented.

**2. Rent roll and owner statement** — **built**
Rent roll: every unit, its tenant, its rent, what is paid and what is owed, as
at a date. Owner statement: for one property over a period — rent collected,
expenses deducted, management fee, net to the owner — printable with the
agent's own letterhead. This is the document that wins the agent as a customer.

**3. Vendor tracking on work orders**
Who was assigned, what they charged, whether it was paid. Feeds straight into
the expenses half of the owner statement.

**4. Lease expiry and renewal reminders**
`leases.ended_on` is already there. A dashboard of what expires in the next 60
days, and later an SMS to the tenant, once that integration lands.

**5. Deposits held**
Not currently modelled at all, and legally distinct from rent in most
jurisdictions — it is the landlord's liability, not their income. Should be its
own account in the chart before any client is told the books are complete.

**6. Recurring rent raising**
Charges are raised by hand today. Monthly generation from the lease is
mechanical and should follow the late-fee rule engine, since it is the same
machinery.

## Deliberately not planned

- **Tenant screening.** Depends on a credit bureau. There is no equivalent to
  wire up in most of the markets these products serve, and pretending otherwise
  would be worse than leaving it out.
- **Owner and tenant portals.** Web platforms are out of scope. Statements go
  out as a printed or emailed PDF instead.
