# THEYE Products

Planned and in-development systems. **Start with [TEMPLATE_REUSE.md](TEMPLATE_REUSE.md)** —
it is the scaffolding recipe every new product follows, and it corrects several things the
root README gets wrong about how the template is shared.

## Existing Systems (in `/`)

- **Car Sales System** (`car_sales_system/`) — dealership inventory and sales
- **Agri POS** (`agri_pos/`) — agricultural inputs, replenishment ledger, till loans
- **Pharma POS** (`pharma_pos/`) — pharmacy inventory with batch and expiry control
- **Supermarket POS** (`supermarket_pos/`) — barcode-first retail checkout
- **Produce System** (`produce_system/`) — truck offloading/onloading ledgers

## New Systems — built

| Product | Directory | Kind | Platforms | Shell |
|---|---|---|---|---|
| Movie Box | `movie_box/` | Media | Android TV, iOS, Windows, Linux | Top nav rail + poster rails |
| School Management | `school_manager/` | Till + admin | Windows, Linux | Shared sidebar |
| Property Management | `property_manager/` | Till + admin | Windows, Linux | Shared sidebar |
| Membership Management | `membership_manager/` | Till + admin | Windows, Linux | Shared sidebar |
| Restaurant Management | `restaurant_manager/` | Till + kitchen | Windows, Linux | Shared sidebar + kitchen grid |

All five analyse with 0 errors and 0 warnings and build a Linux release.

Movie Box is the odd one out: it is not a till, so it takes the theme tokens
without the sidebar shell, the POS-shaped cards or the ledger. See §8 of
TEMPLATE_REUSE.md and `../PROPOSALS/movie-box/PROPOSAL.md`.

## The two shared packages

New products build on these rather than copying the template again:

| Package | Holds |
|---|---|
| `shared/theye_ui` | Glass/liquid theme, the 20 widgets, `CompanyLogo` |
| `shared/theye_pos` | Company profile, storage, sign-in, sidebar shell, setup wizard, audit trail, double-entry books, the eight core tables |

A new till is then a `pubspec.yaml`, a `main.dart` that wires `TheyeStorage` and
`Ledger`, a database that calls `PosCoreSchema.create()` and adds its own tables,
and one screen per sidebar tab. `school_manager/` is the shortest worked example.

The five products that shipped before these packages still carry their own copies
and are deliberately not migrated — that is a separate change, and not one worth
risking a trading till for.

## Adding a New Product

1. Write the proposal: `../PROPOSALS/<product>/PROPOSAL.md` (start from `../PROPOSALS/TEMPLATE.md`)
2. Add it to `../ROADMAP.md` and `../CHECKLIST.md`
3. Once approved, scaffold it by following [TEMPLATE_REUSE.md](TEMPLATE_REUSE.md)

## Actual Layout

The desktop app **is** the product root. There is no `desktop_app/` subfolder — only
`car_sales_system/` uses that split, and it is the exception:

```
<product>/
├── pubspec.yaml
├── .metadata              # must pin Flutter 3.38.3, revision 19074d12f7...
├── lib/
│   ├── main.dart
│   ├── config/            theye_storage.dart, pos_config.dart, countries.dart
│   ├── db/                <product>_database.dart
│   ├── models/            models.dart          (one file, all models)
│   ├── screens/           one file per sidebar tab, flat
│   ├── services/          ledger.dart, receipt_service.dart, ...
│   ├── theme/             glass_liquid_theme.dart, theme_provider.dart
│   └── widgets/           glass_ui.dart, glass_container.dart
├── linux/  windows/
└── control_app/           nested, independent Flutter app (own pubspec,
                           own android/ios/linux/windows, "leon" theme)
```

Note: the theme is **copy-pasted into `lib/theme/`**, not linked from `shared/`. The root
README claims otherwise; `shared/` is a stranded snapshot that nothing imports and that does
not compile. TEMPLATE_REUSE.md §1 has the detail.

**Stack:** Flutter 3.38.3 (pinned), Windows + Linux desktop
**Database:** SQLite via `sqflite` + `sqflite_common_ffi`, raw SQL, no ORM
**Cloud (optional):** Neon Postgres with per-client database provisioning via `access_portal/`

## Setup Wizard Integration

Every product is configured on first run by a wizard specified in `../../docs/QUESTIONNAIRE.md`
— company name, logo, contact, books/financial year, tax, offline/online mode, receipt format,
control centre. It writes `PosProfile` to `company/pos_profile.json` and flips `setupComplete`.

Nothing about a client's identity is hardcoded. Branding is per company (name + logo from the
wizard); **theme colour is per machine**, a user preference persisted to `SharedPreferences`,
not a company field — so a new product does not need a colour fork to look distinct per client.
