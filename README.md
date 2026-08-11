# THEYE

THEYE is 7VoidLabs' multi-product business software container. A buyer visits
**software.7void.uk**, picks the system they need, downloads only that product,
and answers a first‑run questionnaire that fully brands and configures the
system for their company — no rebuild by the developer needed.

## Products

| # | Product | Directory | Status |
|---|---------|-----------|--------|
| 1 | Car Sales System | `car_sales_system/` | White‑label dealer system (desktop + control app) |
| 2 | Agri POS | `agri_pos/` | POS shell (receipts, inventory, loans) |
| 3 | Pharma POS | `pharma_pos/` | POS shell, expiry‑critical |
| 4 | Supermarket POS | `supermarket_pos/` | POS shell, barcode‑first |
| 5 | Produce System | `produce_system/` | Offloading/onloading truck ledgers |

Each product is an **independent, downloadable, customizable** project.
They share only the glass/liquid **theme** (`shared/themes`).

## Platform matrix

Every category ships three pieces:

| Piece | Platforms | Stack |
|---|---|---|
| Staff/main app (`<product>/` or `desktop_app/`) | Windows, Linux | Flutter |
| Control center (`<product>/control_app/` or `mobile_app/`) | Android, iOS, Windows, Linux — **no website** | Flutter |
| Customer website (optional, per client) | Web, client's own domain | Next.js (own web stack) — see `website_template/` |

The control apps sign in with the manager credentials and read the client's
own cloud portal (`/api/control/*`); they require online or offline+online
mode in the main system.

## Store & distribution

- `store_website/` — the software.7void.uk site (Next.js): product downloads
  plus `POST /api/notify`, which receives domain-registration and
  custom-invoice-format requests from installed apps (webhook/e-mail
  delivery, see its README).
- `access_portal/` — the accesstheye.7void.uk portal (Next.js): the sign-in
  website buyers create an account on, and the `/api/control/*` API the control
  apps read. See its README for the tenancy and isolation model.

### Hosting

| Host | Vercel project | Purpose |
|---|---|---|
| `accesstheye.7void.uk` | `theye-access-portal` | accounts + control-centre API |
| `software.7void.uk` | `store_website` | product downloads |

DNS for `7void.uk` is on **Cloudflare**; both hosts are CNAMEd to Vercel and
must be **DNS-only (grey cloud)** — proxying blocks Vercel's certificate
issuance.

### Accounts

Cloud mode is one **Neon Postgres project** holding a `theye_control` database
(companies, accounts, license keys) plus **one database per client company**,
each with its own scoped Postgres login. A buyer signs up at
accesstheye.7void.uk with the license key 7VoidLabs issues on purchase; that
provisions their database and the credentials their till syncs with. The same
account signs in to the control app.
- `scripts/build_linux_releases.sh` — packages Linux release zips into
  `dist/` with the exact filenames the store links to. Windows zips are built
  on a Windows machine (`flutter build windows --release`).

## Rules of this repo

- This repo ships **no company's branding, credentials or artwork**. Every
  client company fills in its own via the setup questionnaire; nothing is
  inherited from any earlier system these products were derived from.
- Cloud mode provisions a **per‑client Neon Postgres database** with its own
  scoped login, inside one shared Neon project (see `access_portal/README.md`);
  the Car Sales System client additionally gets their own AWS resources.
- All customer-visible branding (name, logo, invoice/receipt identity, bank
  details, socials, signature/QR/stamp) comes from the per-company profile
  created by the setup wizard — nothing is hardcoded.

See `docs/QUESTIONNAIRE.md` for the full onboarding specification.

## Viewing the UI without a desktop machine

This repo's `.devcontainer/` gives you a real, interactive Linux desktop in
the browser via [GitHub Codespaces](https://github.com/features/codespaces)
— usable from a phone, no laptop or local install required:

1. On the repo's GitHub page, tap **Code → Codespaces → Create codespace**.
2. Wait for `postCreateCommand` to finish installing Flutter + the Linux
   desktop build deps (a few minutes on first create).
3. Open forwarded port **6080** from the **Ports** tab — that's a noVNC
   desktop (password `vscode`).
4. In a Codespace terminal: `cd car_sales_system/desktop_app && flutter pub
   get && flutter run -d linux` (swap in `agri_pos`, `pharma_pos`,
   `supermarket_pos`, or `produce_system` for the other products). The app
   window opens inside the noVNC tab and is clickable like any desktop app.
5. For the Next.js sites (`store_website`, `website_template`), skip the
   desktop and just `npm install && npm run dev` — forwarded port 3000 opens
   directly in the browser.
# THEYE
