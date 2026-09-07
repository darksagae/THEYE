# THEYE

THEYE is 7VoidLabs' multi-product business software container. A buyer visits
**theye.7void.uk**, picks the system they need, downloads only that product,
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
| 6 | Movie Box | `movie_box/` | Media app for Android TV, iOS, Windows, Linux — not a till |
| 7 | School Management | `school_manager/` | Primary schools — fees, attendance, grid marks entry, class ranking, report cards with aggregate and division, timetable |
| 8 | Secondary Management | `secondary_manager/` | O-level and A-level together — 20/80 and 100% exam, papers per subject, Result 1/2, UACE points, timetable |
| 9 | Campus Management | `campus_manager/` | Universities — coursework/exam split, credit-weighted GPA, progression and retake rules, intakes and study modes, transcripts |
| 10 | Property Management | `property_manager/` | Units, leases, rent arrears, maintenance |
| 11 | Membership Management | `membership_manager/` | Members, plans, renewals, check-in |
| 12 | Restaurant Management | `restaurant_manager/` | Orders, kitchen display, bills |
| 13 | Social Manager | `social_manager/` + `social_worker/` | Facebook, Instagram, YouTube and TikTok — one composer, per-platform captions, validation against what each will actually accept. Not a till: Facebook and Instagram publish through a Cloudflare Worker the operator deploys themselves, which is also the only place a platform token is ever stored. YouTube and TikTok are still clipboard hand-off |
| 14 | Forex Terminal | `forex_terminal/` | Live charts, an order ticket and the trade journal, against the trader's own broker account. The one product that needs a connection: it degrades to cached candles and the books rather than dying. Risk limits are enforced in the trading desk rather than the order ticket, and a live account sends nothing until live is deliberately armed |

Each product is an **independent, downloadable, customizable** project.

They share the glass/liquid **theme**, but note *how*. The five original
products each carry their own copy under `lib/theme/` and `lib/widgets/`, and
those copies have drifted.

New products use **`shared/theye_ui/`**, a real package they depend on by path.
See `build/POS_SYSTEMS/TEMPLATE_REUSE.md` before scaffolding anything.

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

- `store_website/` — **not** what serves theye.7void.uk, despite what this
  line used to say. The live store is a separate Vite app in the `software`
  repo (`/assets/index-*.js`, not Next.js's `/_next/static/`), and it links
  the R2 object keys the build workflows write — `<name>-Setup.exe`,
  `<name>-linux-x64.tar.gz` — from `software.7void.uk`. What lives here is an
  earlier Next.js store whose download links are relative
  (`/downloads/<id>_windows_x64.zip`) against a `public/downloads/` that is
  gitignored and empty, so every one of them 404s. It is kept for
  `POST /api/notify`, which receives domain-registration and
  custom-invoice-format requests from installed apps (webhook/e-mail
  delivery, see its README).
- `access_portal/` — the portal.theye.7void.uk portal (Next.js): the sign-in
  website buyers create an account on, and the `/api/control/*` API the control
  apps read. See its README for the tenancy and isolation model.

### Hosting

| Host | Vercel project | Purpose |
|---|---|---|
| `portal.theye.7void.uk` | `theye-access-portal` | accounts + control-centre API |
| `theye.7void.uk` | `store_website` | product downloads |

DNS for `7void.uk` is on **Cloudflare**; both hosts are CNAMEd to Vercel and
must be **DNS-only (grey cloud)** — proxying blocks Vercel's certificate
issuance.

### Accounts

Cloud mode is one **Neon Postgres project** holding a `theye_control` database
(companies, accounts, license keys) plus **one database per client company**,
each with its own scoped Postgres login. A buyer signs up at
portal.theye.7void.uk with the license key 7VoidLabs issues on purchase; that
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

## Running the apps without a desktop machine (Codespaces + noVNC)

`.devcontainer/` gives you a real, interactive Linux desktop in the browser
via [GitHub Codespaces](https://github.com/features/codespaces) — usable
from a phone, nothing installed locally.

**Create it once:** on the repo page, **Code → Codespaces → Create
codespace**. `postCreateCommand` runs `.devcontainer/setup.sh`, which
installs the Linux desktop build deps and the Flutter SDK (a few minutes).

### 1. Open the desktop

**Ports** tab → port **6080** → open in browser. Password: `vscode`.
Leave that tab open — Flutter app windows render *there*, not in the
terminal.

### 2. Put Flutter on PATH

`flutter: command not found` is nearly always PATH, not a missing install —
`setup.sh` appends the export to `~/.bashrc`, so only shells opened *before*
it ran are missing it.

```bash
ls -la ~/flutter/bin/flutter        # does it exist?
```

**Exists** → just export it (new terminals pick it up automatically):

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter --version                   # expect 3.38.3
```

**Missing** → re-run the installer, then export:

```bash
cd /workspaces/THEYE
bash .devcontainer/setup.sh
export PATH="$HOME/flutter/bin:$PATH"
flutter --version
```

`flutter --version` must print **3.38.3**. If it says `unknown source`, the
SDK was fetched without tags — delete `~/flutter` and re-run `setup.sh`,
which full-clones precisely to avoid that.

### 3. Pick the branch you want to run

```bash
cd /workspaces/THEYE
git fetch origin
git checkout <branch>
git pull origin <branch>
```

### 4. Run a product

```bash
export DISPLAY=:1                                   # the noVNC desktop's display
cd /workspaces/THEYE/car_sales_system/desktop_app   # or agri_pos, pharma_pos,
                                                    # supermarket_pos, produce_system
git checkout -- pubspec.lock                        # undo any local re-resolve
flutter clean
flutter pub get
flutter run -d linux                                # lowercase 'linux'
```

`DISPLAY` matters: terminals don't inherit it, so without it the build
succeeds and then dies with `Gtk-WARNING **: cannot open display:`. If `:1`
is wrong, `ls /tmp/.X11-unix/` shows which exists (`X1` → `:1`, `X0` → `:0`).

The window appears in the **noVNC tab**. Press `r` in the terminal to hot
reload, `q` to quit. Run one product at a time.

### 5. The Next.js sites

No desktop needed — forwarded port 3000 opens directly:

```bash
cd /workspaces/THEYE/store_website    # or website_template
npm install
npm run dev
```

### Gotchas

| Symptom | Cause / fix |
|---|---|
| `flutter: command not found` | PATH — see step 2, or open a fresh terminal |
| `unknown source` as the version | SDK cloned without tags; `rm -rf ~/flutter` and re-run `setup.sh` |
| `qr_flutter … version solving failed` | Same root cause as above — the SDK version isn't resolving |
| `IconData can't be extended` | Wrong Flutter version. Must be 3.38.3, the revision every `.metadata` pins |
| `Gtk-WARNING … cannot open display:` | `DISPLAY` unset — `export DISPLAY=:1` |
| Build succeeds, no window | noVNC tab (port 6080) isn't open, or `DISPLAY` unset |
| `-d Linux` doesn't match | Device id is lowercase `linux` |
| `NN packages have newer versions` | Expected and harmless — the SDK is pinned, so pub reports newer packages it deliberately won't take |

## Building releases

There are 28 apps in `.github/apps.json` — 14 products and their 14 control
apps — and every build route reads that one list through
`.github/scripts/pick_apps.py`. A name that is right in one route is right in
all of them.

### Linux — no CI needed

`scripts/build_linux_releases.sh` builds every app on any Linux machine,
including a Codespace or a cloud agent container. `_dist/build_one.sh <name>
<path> <exe> "<Display>"` does one app, using the same bundling, AppRun and
icon steps as the workflow, so a bundle built by hand and one built by CI are
the same bundle. Output is `<name>-linux-x64.tar.gz` and
`<name>-x86_64.AppImage` in `_dist/`.

`.github/workflows/build-linux.yml` does the same thing on a runner, for when
you want it to happen without you.

### Windows — the one platform that needs a machine we don't have

Flutter cannot cross-compile a Windows desktop app from Linux, so Windows is
the only target that genuinely needs a remote host. There are three routes,
and they produce byte-identical outputs because they run the same steps
against the same catalogue:

| Route | Cost | Shape |
|---|---|---|
| `.github/workflows/build-windows.yml` | GitHub minutes, Windows billed at **2×** the allowance | Dispatch-only, one parallel job per app, `apps:` narrows it to one |
| `azure-pipelines.yml` | Azure Pipelines free tier: **1,800 min/month, no Windows surcharge**, 1 job at a time, 60 min cap | Same picker, same installer, same object keys; needs an Azure DevOps org with billing linked |
| Any Windows PC | free | `flutter build windows --release`, then `scripts/publish_dist.sh` |

Each route produces two files per app:

- `<name>-Setup.exe` — Program Files, Start Menu shortcut, uninstaller,
  built with Inno Setup from `installer/app.iss`
- `<name>-windows-portable.zip` — extract-and-run

A workflow only appears in the Actions list if it exists on the **default**
branch (a `workflow_dispatch` rule), but the branch picker still controls
which code is checked out and built.

### macOS

`codemagic.yaml`, on Codemagic's free 500 monthly minutes — which are macOS
only. There is deliberately no macOS GitHub workflow: GitHub bills a macOS
minute at 10×, so a single mis-clicked dispatch would be more than a month's
entire allowance.

### Publishing what is already built

`scripts/publish_dist.sh` uploads bundles from `_dist/` to the download
bucket using the exact object keys the site asks for. It builds nothing — it
exists because building and publishing are separate jobs and only one of them
needs a runner. Credentials come from the environment (`R2_ACCOUNT_ID`,
`R2_BUCKET`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) and it refuses,
rather than skipping, when they are absent.

## Excel front-ends

`excel_pos/` holds Excel/VBA front-ends that read and write the *same*
SQLite databases as the desktop apps — not exports, the same files. Eight
pilots; see [`excel_pos/README.md`](excel_pos/README.md) for the index and the
two check tools.

The three school ones are built around **bulk mark entry**: a class of
forty-five in a grid rather than a dialog per pupil, which is the one thing
Excel is genuinely better at than the app. Secondary carries a column per
paper per assessment component; campus computes the course total by weight and
writes it back the way the app does.
# THEYE
