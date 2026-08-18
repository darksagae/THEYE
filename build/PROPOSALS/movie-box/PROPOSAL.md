# Movie Box — Media App Proposal

**Status:** 📋 Concept
**Created:** 2026-08-18
**Owner:** [To be assigned]

> **Supersedes** the earlier cinema-ticketing proposal of the same name. That described a box
> office till — seats, showtimes, concession POS. This is a different product: a media app for
> televisions and personal devices. The ticketing concept is not carried forward here.

---

## Overview

A **white-label media application** for televisions, phones and desktops. The operator loads
their own catalogue; the app is the browse-and-play shell around it.

Reference interface: a ten-foot layout with a top navigation rail (Home / Movies / TV Series /
Anime / Kids / Short), a hero banner carrying rating · year · genre, a **Continue Watching**
rail with per-title progress, and poster rails beneath.

### Category
- [x] Media / entertainment application
- [ ] POS system — **this is not a till**; it takes payments from nobody and keeps no books

### Scope note

Per the repo's own rule (root `README.md`, "Rules of this repo"), THEYE ships no company's
branding, credentials or artwork. Movie Box holds to that: **no catalogue, no content sources
and no artwork are bundled or scraped.** It is the player and the catalogue shell; the operator
supplies material they hold the rights to, the same way every other THEYE product is filled
with the client's own data on first run.

---

## Platforms

| Target | Status |
|---|---|
| **Android TV / Google TV** | Supported. One APK serves phone and TV — add `<uses-feature android:name="android.software.leanback" android:required="false"/>` plus a `LEANBACK_LAUNCHER` intent filter. |
| **iOS** (iPhone / iPad) | Supported. |
| **Windows, Linux** | Supported — same targets as every existing product. |
| **Apple TV (tvOS)** | **Not delivered.** Flutter has no tvOS target. Decided: out of scope; the iOS build AirPlays to an Apple TV, which covers the common case. |
| Samsung Tizen / LG webOS | Not Flutter. Separate builds if genuinely required. |

"On TVs" is therefore deliverable as **Android TV / Google TV**, which covers the large
majority of the smart-TV install base. Flagging this rather than letting "TVs" quietly imply
Apple TV as well.

`pharma_pos/control_app/` is the in-repo precedent for a Flutter app carrying
`android/ios/linux/windows` together.

---

## What it reuses from the template — and what it does not

Reuses (see `../../POS_SYSTEMS/TEMPLATE_REUSE.md`):

- **All design tokens** — `GlassLiquidTheme` colours, the accent ramp, spacing 4/8/16/24/32/48,
  the five radii, the eight text styles. The palette's near-black surface
  (`_currentBackground = 0xFF0A0A0A`) already matches a media UI, so this lands visually
  consistent with the POS products by default.
- **Chrome widgets** — `GlassContainer`, `GlassCard`, `GlassDialog`, `GlassField`,
  `GlassButton` for the nav rail, overlays, dialogs and settings.
- `ThemeProvider` and its presets / hue-intensity persistence.
- A trimmed setup wizard and `CompanyLogo` for operator branding.

Does **not** reuse:

- **The 280px sidebar shell.** A ten-foot UI is a top rail plus horizontal carousels.
- `GlassListCard`, `GlassDataTable`, `GlassStatCard` — POS-shaped, no place here.
- `Ledger` and the chart of accounts — this product sells nothing.
- `receipt_service.dart`, `pdf`, `printing`, `postgres`, `mailer`.

Glass belongs on the chrome, not over the artwork: posters are the content and must not sit
behind a frosted layer.

---

## Screens

| Screen | Contents |
|---|---|
| `HomeScreen` | Hero banner (backdrop, ★ rating · year · genres), Continue Watching rail, Trending rail, Categories |
| `CategoryScreen` | Poster grid per section — Movies / TV Series / Anime / Kids / Short |
| `DetailScreen` | Metadata, synopsis, season + episode list, Play, Add to list |
| `PlayerScreen` | Playback, resume from saved position, subtitle and audio track selection |
| `SearchScreen` | Title search |
| `MyListScreen` | Saved titles |
| `SettingsScreen` | Operator branding, playback defaults, theme |

New widgets, built on the shared tokens: `TopNavRail`, `HeroBanner`, `ContentRail`
(horizontal carousel), `PosterCard`, `ContinueWatchingCard` (poster + progress bar +
"21% watched"), `FocusRing`.

---

## The three hard parts

**1. D-pad focus navigation.** A television has no cursor. Every interactive element needs a
visible focused state and a sane traversal order, using Flutter's `Focus`,
`FocusTraversalGroup` and `DirectionalFocusIntent`. Rails must scroll the focused card into
view. **None of these APIs appear anywhere in this repo today** — there is no in-house pattern
to copy, so `FocusRing` gets built once and every card routes through it. This is the item most
likely to be underestimated.

**2. Three template assumptions break off the desktop.**

- `databaseFactoryFfi` (used unconditionally in `pharma_pos/lib/db/pos_database.dart`) is
  desktop-only. Android and iOS need plain `sqflite`, selected behind a platform switch.
- `theye_storage.dart` writes to a deliberately visible `%PUBLIC%\Theye` / `~/Theye`. Sandboxed
  mobile platforms reject that — mobile needs `getApplicationDocumentsDirectory()`.
- `window_manager` is desktop-only and must not be called on mobile.

**3. Video playback on Linux.** `video_player` has no Linux implementation and Linux is a
required target, so `media_kit` is the candidate. Confirm its licence terms before committing.

---

## Data

`lib/db/movie_box_database.dart`, version 1, single `_create`, no `_upgrade` ladder yet.
Follows the `PosDatabase` shape — private-constructor singleton, `PRAGMA foreign_keys = ON`.

Tables: `titles`, `seasons`, `episodes`, `categories`, `title_categories`, `watch_progress`
(title/episode, position, percent, updated_at), `my_list`, `profiles`, `settings`.

No `staff`, `shifts`, `accounts` or `journal_*` — none of the POS bookkeeping applies.

---

## Verification

```bash
cd movie_box
flutter analyze && flutter test
flutter build linux --release
export DISPLAY=:1 && flutter run -d linux     # desktop first
flutter build apk                              # then sideload to Android TV or a TV emulator
```

The acceptance test that matters: **navigate the entire app with a D-pad only**, never
touching a mouse or touchscreen. Every element must show focus, and no rail may trap it.
Then play a title, exit at 30%, reopen, and confirm Continue Watching shows it at 30% and
resumes there. Confirm the operator's logo and name appear in the nav rail.

---

## Status

**Built.** See `movie_box/` and its README. Analyze is clean (0 errors, 0 warnings, 0 infos),
19 tests pass, `flutter build linux --release` succeeds.

Not yet verified: the APK, and the D-pad walkthrough on real TV hardware — the build container
had no Android SDK and no display. Both are written up as the acceptance test in
`movie_box/README.md`.

## Decisions taken

- **Apple TV: out of scope.** Flutter cannot target tvOS. "On TVs" ships as Android TV /
  Google TV, which is the large majority of the smart-TV install base. The iOS build AirPlays
  to an Apple TV. Revisit only if a native tvOS app gets its own budget.
- **Catalogue ingestion: folder scan or JSON manifest**, both operator-controlled. `titles` and
  `episodes` each carry a nullable `source_path` *and* a nullable `source_uri`, so adding a
  remote source later is a code change rather than a schema migration.
- **iOS: deferred, not designed out.** The `ios/` folder exists and the code stays iOS-clean,
  but no CI job is added — that needs an Apple Developer account, a `macos-latest` runner and
  signing certificates, none of which exist in this repo. A credentials problem, not a code one.

## Still open

- **Android CI.** `.github/workflows/build-windows.yml` has no Android job. Adding one is
  straightforward (the existing runners can build an APK) but was left out of the first pass.
- **Artwork ingestion.** Posters and backdrops are read from paths the manifest supplies. A
  folder scan currently finds no artwork at all, so a scanned library falls back to title text
  on every card. Worth a convention (`<video>.poster.jpg` alongside the file, say).
