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

## Platform matrix (mirrors the NSB system)

Every category ships three pieces:

| Piece | Platforms | Stack |
|---|---|---|
| Staff/main app (`<product>/` or `desktop_app/`) | Windows, Linux | Flutter |
| Control center (`<product>/control_app/` or `mobile_app/`) | Android, iOS, Windows, Linux — **no website** | Flutter |
| Customer website (optional, per client) | Web, client's own domain | Next.js (own web stack, like nsbmotors.com) — see `website_template/` |

The control apps sign in with the manager credentials and read the client's
own cloud portal (`/api/control/*`); they require online or offline+online
mode in the main system.

## Store & distribution

- `store_website/` — the software.7void.uk site (Next.js): product downloads
  plus `POST /api/notify`, which receives domain-registration and
  custom-invoice-format requests from installed apps (webhook/e-mail
  delivery, see its README).
- `scripts/build_linux_releases.sh` — packages Linux release zips into
  `dist/` with the exact filenames the store links to. Windows zips are built
  on a Windows machine (`flutter build windows --release`).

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
