# Restaurant Management — what the market ships

Sources: [Quantic, "Restaurant POS system
features"](https://getquantic.com/restaurant-pos-system-features/) ·
[AIO, POS features
checklist](https://aioapp.com/blog/restaurant-pos-features-checklist) ·
[Aireus, "Restaurant POS system
features"](https://www.aireuspos.com/blog/restaurant-pos-system-features)

## Table stakes

| Feature | Have it? |
|---|---|
| Fast order entry by category | **Yes** |
| Menu management and pricing | **Yes** |
| Kitchen display / printer routing | **Yes** (display; no printer routing) |
| Payments, mixed tenders | **Yes** |
| Offline operation and recovery | **Yes** — local SQLite, no server to lose |
| Role permissions | **Yes** — shared staff/manager model |
| Sales reporting | Partial — the books, no product-mix report |
| **Split and merged checks** | No |
| **86 an item** (mark it sold out) | Column exists; no way to set it |
| Floor plan, table moves, server transfers | No |
| Seat-level ordering and course timing | No |

The full-service gap is consistently the same one across all three sources:
**split checks**. It is the first question a restaurant with table service
asks, and there is no workaround — a bill that cannot be split has to be
settled on paper, which defeats the till.

Kitchen display systems are reported to cut order errors substantially, which
is the one item on this list we already have.

## Where we stand

`restaurant_manager/` today:

| | |
|---|---|
| Screens | Terminal, Kitchen, Menu, Books, Audit, Staff, Settings |
| Tables | `tables_`, `menu_items`, `orders`, `order_items`, `order_payments` |

Two things the schema already gets right and no screen uses:

- **`menu_items.available`** exists, defaults to 1, and nothing can change it.
  86'ing an item is a one-screen feature sitting on a finished column.
- **`order_items` copies `name` and `unit_price`** off the menu at the moment
  of ordering, so editing a price tomorrow cannot rewrite last night's
  takings. That is what makes split bills safe to build: the line already
  carries its own money.

`order_payments` is already one-to-many against an order, so partial settlement
is representable today — what is missing is the way to split the *lines*.

## Backlog

**1. Split and merge a bill** *(building now)*
Split by line (move items to a second check), split evenly by cover, and merge
two open checks into one. Each resulting check settles independently through
the existing `order_payments`.

**2. 86 an item** *(building now)*
A toggle on the menu screen that greys the item out on the terminal and shows
it struck through on the kitchen display. One column, already there.

**3. Product-mix report**
What sold, how much of it, at what margin, by daypart. The books answer "how
much did we take"; this answers "what should we stop making".

**4. Floor plan and table moves**
`tables_` has labels and seat counts but no position, so there is no plan to
draw. Moving a party between tables currently means voiding and re-keying.

**5. Printer routing**
Send drinks to the bar and food to the kitchen. Depends on the thermal-printer
integration already on the roadmap for Q3.

**6. Course timing and seat-level ordering**
Fine-dining features. Real, but a long way down the list for the venues these
products are sold to.

## Deliberately not planned

- **Online ordering and delivery-aggregator integrations.** Web platforms are
  out of scope, and each aggregator is a separate contract as much as a
  separate API.
- **Card-present payment terminals.** Waiting on the payment-gateway
  integration; the till books cash, mobile money and bank transfers today,
  which is what these venues take.
