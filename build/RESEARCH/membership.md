# Membership Management — what the market ships

Sources: [GymMaster,
features](https://www.gymmaster.com/gymmaster-features/) ·
[Gymflow, "A gym owner's guide to gym
software"](https://gymflow.io/blog-posts/gym-owners-guide-my-5-best-gym-software-solutions)
· [Kisi, "Best gym management systems
compared"](https://www.getkisi.com/blog/best-gym-management-systems-compared)

## Table stakes

| Feature | Have it? |
|---|---|
| Member records | **Yes** |
| Plans and pricing | **Yes** |
| Subscriptions, renewals, expiry | **Yes** |
| Payments and receipting | **Yes** |
| Check-in at the desk | **Yes** |
| **Freeze / pause a membership** | **Yes** — built |
| **Upgrade / downgrade / cancel mid-term** | No |
| Class and session booking | No |
| Door access control | No |
| **At-risk member detection** | **Yes** — built |
| No-show and expiry reminders | No |

Freeze is the one that stands out. Every source lists it, and it is the single
most common thing a member asks for — travel, injury, a lean month. A system
that cannot express it forces the front desk to cancel and re-sell, which loses
the member's history and usually the member.

The other recurring theme is **retention**: the sources treat visit frequency
as the leading indicator, on the reasoning that a member who stops coming stops
paying a month or two later. Catching that while they are still paying is the
whole argument for the software.

## Where we stand

`membership_manager/` today:

| | |
|---|---|
| Screens | Front desk, Members, Renewals, Books, Audit, Staff, Settings |
| Tables | `plans`, `members`, `subscriptions`, `payments`, `check_ins` |

`check_ins` records every visit with a timestamp and whether it was allowed.
**That is the entire input an at-risk report needs** — it is already being
written and nothing reads it back. Same shape as the school's unused `marks`
table: the data was captured, the report was not built.

`subscriptions` has `starts_on` and `ends_on` and no notion of suspension, so
freeze needs a schema change rather than a screen. That is the honest reason it
is not already there.

## Backlog

**1. Freeze / pause a membership** — **built**
A hold with a start and an end, which pushes `ends_on` out by the days held so
the member gets back exactly what they paid for. Frozen members are refused at
the door with a reason rather than a flat "not allowed", and the front desk can
lift a hold early.

**2. At-risk members** — **built**
A report of active members whose last check-in is older than a threshold, and
whose visit rate has fallen against their own previous rate — the second half
matters, because a member who always came twice a month is not at risk for
having missed a fortnight. Purely a read over `check_ins`.

**3. Upgrade / downgrade mid-term**
Pro-rate the remainder of the old plan against the new one, take or refund the
difference, and post both sides to the ledger. Needs the same date arithmetic
as freeze, so it follows it.

**4. Cancellation with a reason**
`members.active` is a flag with no story attached. Why people leave is the
other half of the retention picture, and it costs one column and one dialog.

**5. Class and session booking**
Capacity, a waitlist, and attendance against the booking. The largest item
here, and a real second product surface rather than a screen.

**6. Expiry and no-show reminders**
Depends on the SMS integration on the roadmap for Q3.

## Deliberately not planned

- **Door access hardware.** Turnstiles and RFID controllers are per-vendor
  integrations, and none of the venues in view have one. The desk check-in is
  the access control.
- **A member self-service app.** Out of scope for this suite.
