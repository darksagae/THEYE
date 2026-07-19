# THEYE

THEYE is 7VoidLabs' multi-product business software container. A buyer visits
**software.7void.uk**, picks the system they need, downloads only that product,
and answers a first‑run questionnaire that fully brands and configures the
system for their company — no rebuild by the developer needed.

## Products

| # | Product | Directory | Status |
|---|---------|-----------|--------|
| 1 | Car Sales System | `car_sales_system/` | White‑label of the proven NSB frame |
| 2 | Agri POS | `agri_pos/` | POS shell (receipts, inventory, loans) |
| 3 | Pharma POS | `pharma_pos/` | POS shell, expiry‑critical |
| 4 | Supermarket POS | `supermarket_pos/` | POS shell, barcode‑first |
| 5 | Produce System | `produce_system/` | Offloading/onloading truck ledgers |

Each product is an **independent, downloadable, customizable** project.
They share only the glass/liquid **theme** (`shared/themes`).

## Rules of this repo

- The original NSB project at `~/Desktop/NSB` is the reference frame. It is
  **never modified** and its `.env`/credentials are **never reused** — every
  client company fills its own credentials via the setup questionnaire.
- Cloud mode provisions a **per‑client Neon Postgres database**; the Car Sales
  System client additionally gets their own AWS resources.
- All customer-visible branding (name, logo, invoice/receipt identity, bank
  details, socials, signature/QR/stamp) comes from the per-company profile
  created by the setup wizard — nothing is hardcoded.

See `docs/QUESTIONNAIRE.md` for the full onboarding specification.
