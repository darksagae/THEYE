# Reusing the THEYE template for a new product

> **Read this box first — the recipe below has been superseded for new work.**
>
> When this was written, the only way to reuse the template was to copy files out
> of an existing product. That is no longer true. There are now two real packages:
>
> | Package | Holds |
> |---|---|
> | `shared/theye_ui` | Glass/liquid theme, the 20 widgets, `CompanyLogo` |
> | `shared/theye_pos` | Company profile, storage, sign-in, sidebar shell, setup wizard, audit trail, double-entry books, the eight core tables |
>
> A new till depends on both by path and is then a `pubspec.yaml`, a `main.dart`
> that wires `TheyeStorage.configure()` and `Ledger.configure()`, a database that
> calls `PosCoreSchema.create()` before adding its own tables, and one screen per
> sidebar tab. `school_manager/` is the shortest worked example; the other three
> built in the same pass are `property_manager/`, `membership_manager/` and
> `restaurant_manager/`.
>
> The rest of this document is still worth reading. §1 explains what the template
> actually is and where the five original copies have drifted, §4 is the widget
> reference, §5 covers branding versus theming, and §6 lists the four places
> outside a product directory where it has to be registered or it will never ship.
> Only the file-copying in §3 is replaced by the packages above.


Every THEYE product wears the same glass/liquid look. This is how a new one inherits it
instead of reinventing it.

Read this before scaffolding anything.

---

## 1. What the template actually is

The root `README.md` says the products "share only the glass/liquid theme (`shared/themes`)".
**They do not.** As of this writing:

- `shared/` holds exactly two files and **nothing in the repo imports it**. There is no path
  dependency, no symlink, no `dependency_overrides`.
- It cannot even compile where it sits: `shared/themes/theme_provider.dart:3` imports
  `'../widgets/glass_liquid_theme.dart'`, a path that only exists in the car-sales tree.

`shared/` is a stranded snapshot. **Do not copy from it.** The living template is copy-pasted
per product, and these are the canonical copies:

| Piece | Copy from |
|---|---|
| Design tokens (colours, spacing, radii, text styles) | `pharma_pos/lib/theme/glass_liquid_theme.dart` |
| Theme state (presets, hue/intensity, persistence) | `pharma_pos/lib/theme/theme_provider.dart` |
| Component library — 15 widgets | `supermarket_pos/lib/widgets/glass_ui.dart` |
| Primitives — 5 widgets | `supermarket_pos/lib/widgets/glass_container.dart` |
| Storage paths | `pharma_pos/lib/config/theye_storage.dart` |
| Company profile | `pharma_pos/lib/config/pos_config.dart` |
| Setup wizard | `pharma_pos/lib/screens/setup_wizard_screen.dart` |
| Sidebar shell | `pharma_pos/lib/screens/home_screen.dart` |
| Double-entry books | `pharma_pos/lib/services/ledger.dart` |
| Multi-platform app (android/ios/linux/windows) | `pharma_pos/control_app/` |

### Known drift between the existing copies

The copies have diverged. When you take one, take the better of them:

- `pharma_pos/glass_ui.dart` renders focus/selection in **white**; `supermarket_pos` and
  `produce_system` use `GlassLiquidTheme.accentBlue`. Prefer the accent version.
- `agri_pos` rebuilt `GlassHeader` with a `LayoutBuilder` for responsive title wrapping;
  the others use a fixed `Padding` + `Row`. Prefer agri's.
- All four now use the clean `SharedPreferences` key names (`'theme_key'`, not a
  brand-prefixed one) — `supermarket_pos` had it right first; `pharma_pos`,
  `produce_system` and the stranded `shared/themes/` copy were fixed to match.
- `pharma_pos/lib/main.dart` and `supermarket_pos/lib/main.dart` **both still declare
  `class AgriPosApp`.** A copy-paste artefact. Do not propagate it — name your app class
  after your product.

---

## 2. Layout: where things actually go

The desktop app **is** the product root. There is no `desktop_app/` subfolder — only
`car_sales_system/` uses that split, and it is the exception, not the pattern.

```
<product>/
├── pubspec.yaml
├── .metadata              # pins Flutter 3.38.3 — see below
├── analysis_options.yaml
├── lib/
│   ├── main.dart
│   ├── config/            theye_storage.dart, pos_config.dart, countries.dart
│   ├── db/                <product>_database.dart
│   ├── models/            models.dart          (one file, all models)
│   ├── screens/           one file per sidebar tab, flat
│   ├── services/          ledger.dart, receipt_service.dart, ...
│   ├── theme/             glass_liquid_theme.dart, theme_provider.dart
│   └── widgets/           glass_ui.dart, glass_container.dart
├── linux/   windows/      platform folders (no android/ios for POS products)
├── test/
└── control_app/           nested, independent Flutter app — own pubspec,
                           own android/ios/linux/windows, "leon" theme,
                           shares no code with the parent
```

`lib/` is flat — one file per concern, no feature-folder nesting. There is no `providers/`
or `utils/`: the only `Provider` registered is `ThemeProvider`, and everything else uses
static singletons (`PosConfig.instance`, `PosDatabase.instance`, `Session.instance`).

---

## 3. Scaffolding a new product

```bash
flutter create --platforms=linux,windows --project-name <product> <product>/
```

**1. `.metadata`** — must pin the same revision as every other product:

```yaml
version:
  revision: "19074d12f7eaf6a8180cd4036a430c1d76de904e"   # Flutter 3.38.3
  channel: "stable"
```

A different revision is what produces the `IconData can't be extended` build failure listed
in the root README's gotcha table. This is not optional.

**2. `pubspec.yaml`** — copy pharma's dependency block. `sdk: ^3.9.2`, `publish_to: 'none'`,
`version: 1.0.0+1`. Drop `postgres`/`mailer` until cloud sync is actually wired.

**3. Copy verbatim, then rename:**
- `lib/theme/glass_liquid_theme.dart`, `lib/theme/theme_provider.dart`
- `lib/widgets/glass_ui.dart`, `lib/widgets/glass_container.dart`
- `lib/config/theye_storage.dart`
- `analysis_options.yaml`, `.gitignore`

**4. `lib/main.dart`** — copy pharma's. Change three things: the db filename, the title
fallback string, and the app class name. Keep the `ChangeNotifierProvider` +
`Consumer<ThemeProvider>` wiring exactly as-is:

```dart
return ChangeNotifierProvider(
  create: (_) => ThemeProvider()..loadFromPrefs(),
  child: Consumer<ThemeProvider>(
    builder: (context, theme, _) => MaterialApp(
      theme: ThemeData(
        scaffoldBackgroundColor: GlassLiquidTheme.currentBackground,
        colorScheme: ColorScheme.fromSeed(seedColor: GlassLiquidTheme.accentBlue),
```

**5. `lib/config/pos_config.dart`, `countries.dart`** — copy, then add your product's fields
to `PosProfile`. It is a plain class with hand-written `toJson`/`fromJson`, persisted as
`company/pos_profile.json`.

**6. `lib/screens/setup_wizard_screen.dart`** — copy, then re-cut the `_steps` list and the
`_stepX` index constants for your product. The shape stays: one `StatefulWidget`, an
`int _step`, parallel `switch (_step)` blocks in `_validate()` and `_buildBody()`, save on
every advance, `setupComplete = true` at finish. See `docs/QUESTIONNAIRE.md` for what each
step must ask.

**7. `lib/db/<product>_database.dart`** — new file, `version: 1`, single `_create`, no
`_upgrade` ladder yet. Follow `PosDatabase` exactly: private-constructor singleton,
`databaseFactoryFfi`, `PRAGMA foreign_keys = ON`, seed the first manager account and
`Ledger.chartOfAccounts`. **Change the `hashPassword` salt to your product name** —
it is `sha256('<product>::' + password)`.

**8. `lib/screens/home_screen.dart`** — copy, change the `'Pharmacy Point of Sale'` subtitle,
and rewrite the `_tabs` list. Adding a screen is one file in `screens/` plus one tuple:

```dart
List<(String, IconData, Widget)> get _tabs {
  final manager = Session.instance.isManager;
  return [
    ('Front Desk', FontAwesomeIcons.cashRegister, const FrontDeskScreen()),
    if (manager) ...[
      ('Manager Stats', FontAwesomeIcons.chartLine, const ManagerStatsScreen()),
    ],
    ('Settings', FontAwesomeIcons.gear, const SettingsScreen()),
  ];
}
```

---

## 4. Using the components

Every screen body is a `GlassScreen` with a `GlassHeader`. Do not build a `Scaffold` —
screens render inside the home screen's, so the sidebar gradient shows through.

| Need | Widget |
|---|---|
| Page body | `GlassScreen` |
| Title bar | `GlassHeader` (+ `GlassPill` for counts, `GlassActionButton` for actions) |
| Search | `GlassSearchBar` |
| List row | `GlassListCard` (+ `GlassChip` for status badges) |
| Headline figure | `GlassStatCard` |
| Panel / table | `GlassPanel`, `GlassDataTable` |
| Form input | `GlassField`, or `glassInputDecoration(...)` on a raw field |
| Dialog | `GlassDialog` + `GlassDialogButton` |
| Picker | `GlassSegmented<T>` |
| Empty list | `GlassEmptyState` |
| Raw primitives | `GlassContainer`, `GlassCard`, `GlassButton`, `GlassFloatingPanel` |

Icons are `font_awesome_flutter`. Text is `GoogleFonts.poppins`.

The sidebar is hand-rolled per product as private methods on the home screen
(`_buildSidebar`, `_buildLogo`, `_buildNavigationItems`, `_navItem`, `_buildUserInfo`) —
width 280, radius 20, `BackdropFilter` blur 16, `white@8%` fill, `white@25%` border. Copy it
as-is so every product's shell is identical.

---

## 5. Branding vs. theming — they are different things

- **Branding is per company.** Name and logo come from the setup wizard into
  `PosConfig.instance.profile`, stored under `company/`. Every logo should render through
  `CompanyLogo`, whose fallback is the company's initials — **never a bundled image**, so one
  client's artwork can never appear on another client's receipts.
- **Colour is per machine, not per company.** `ThemeProvider` persists a named preset or a
  hue/intensity pair to `SharedPreferences` on that install. Nothing reads a colour off the
  company profile. Two tills for the same company can legitimately look different.

So a new product does **not** need a colour fork to look distinct for a given client. It gets
that for free.

### Known defects to fix on the way in, not inherit

1. `GlassLiquidTheme.updateBackgroundColors` shifts its arguments by one field —
   `primary` writes `_currentBackground`, `secondary` writes `_glassPrimary`, `accent` writes
   `_glassSecondary` — and `_glassAccent` is never assigned at all, so the public
   `glassAccent` getter returns a frozen `0xFF2A2A3E` that no theme change ever moves.
2. The `nsb_` SharedPreferences prefix (see §1).
3. `glass_ui.dart` and the sidebars hardcode `white@8%` / `white@25%` / radius 16 rather than
   referencing the token constants, so the theme file is not really the single source of
   truth. Leave this alone unless you intend a visual change.

---

## 6. Register the product outside its own directory

Easy to forget, and the product is not shippable without them:

| File | What to add |
|---|---|
| `.github/workflows/build-windows.yml` | a `matrix.include` entry: `{name, path, exe, display}` |
| `scripts/build_linux_releases.sh` | your product to the `for app in …` loop |
| `store_website/app/page.tsx` | an entry in the `products` array (id, icon, name, blurb, features) |
| `README.md` | a row in the products table |
| `excel_pos/<product>/` | optional Excel sibling — every existing product has one |

---

## 7. Verify

```bash
export PATH="$HOME/flutter/bin:$PATH"
flutter --version              # must print 3.38.3
cd <product>
flutter analyze                # zero issues
flutter test
flutter build linux --release
export DISPLAY=:1 && flutter run -d linux
```

Then walk day one as a real client would, in the noVNC tab:

1. Fresh launch lands on the **setup wizard**, not the login screen (`setupComplete` is false).
2. Complete it, upload a logo. Relaunch — it now opens on `LoginScreen`, shows that logo, and
   the window title is the company name.
3. Log in as `manager` / `manager`.
4. Put the new product side by side with `pharma_pos`. The shell must be
   **indistinguishable** — same 280px frosted sidebar, same card treatment, same type.
5. Change the theme hue in Settings, relaunch, confirm it persisted — and confirm the key is
   `theme_hue`, not `nsb_theme_hue`.

---

## 8. When the template does not fit

Not every product is a till. **Movie Box** is a media app for TVs, iOS, Windows and Linux —
a ten-foot interface with a top nav rail and horizontal poster rails, driven by a remote's
D-pad. It reuses the **tokens** (`GlassLiquidTheme` colours, spacing, radii, text styles) and
the chrome widgets (`GlassContainer`, `GlassCard`, `GlassDialog`, `GlassField`) but **not**
the sidebar shell, and not the POS-shaped `GlassListCard` / `GlassDataTable` / `GlassStatCard`.

Three assumptions in this template break outside desktop, and any product targeting phones
or TVs must handle them explicitly:

- **`databaseFactoryFfi` is desktop-only.** Android/iOS need plain `sqflite`, chosen behind a
  platform switch at open time.
- **`theye_storage.dart` writes to a visible `%PUBLIC%\Theye` / `~/Theye`.** Sandboxed mobile
  platforms reject that; they need `getApplicationDocumentsDirectory()`.
- **`window_manager` is desktop-only** and must not be called on mobile.

See `../PROPOSALS/movie-box/PROPOSAL.md`.
