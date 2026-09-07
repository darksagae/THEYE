# Movie Box

A **white-label media application** for televisions, phones and desktops. The
operator supplies their own catalogue; this is the browse-and-play shell around
it.

Unlike every other product in this repo, Movie Box is not a till. It takes no
payments and keeps no books.

## Platforms

| Target | Status |
|---|---|
| Android TV / Google TV | Supported — one APK serves phone and TV (leanback declarations in `android/app/src/main/AndroidManifest.xml`) |
| Android phone / tablet | Supported |
| iOS | Code is iOS-clean; no CI job (needs an Apple Developer account, a macOS runner and signing certs) |
| Windows, Linux | Supported |
| **Apple TV (tvOS)** | **Not possible.** Flutter has no tvOS target. AirPlay from the iOS build, or write a separate native app. |
| Samsung Tizen / LG webOS | Not Flutter. |

## What ships, and what does not

Nothing here contains a catalogue, artwork, branding or credentials — the same
rule the rest of the repo follows. Movie Box indexes what the operator points it
at, and nothing else. There are no bundled content sources and nothing is
scraped. A title with no poster falls back to its own name; an operator with no
logo gets their initials, never someone else's mark.

## Design

Movie Box uses the shared `theye_ui` package, so it wears the same glass/liquid
theme as the POS products — same palette, spacing, radii and type.

It does **not** use the 280px sidebar shell. A ten-foot interface is a top nav
rail plus horizontal poster rails. Glass belongs on the chrome — nav, dialogs,
settings — not over the artwork, so `PosterCard` is deliberately not a
`GlassCard`.

### D-pad navigation

A television has no cursor, which is the one genuinely new problem here and the
thing most likely to be underestimated. Everything interactive goes through
`lib/widgets/focus_ring.dart`, which gives it:

- a focused state visible across a room (3px accent border, scale, glow — three
  redundant signals, so it survives colour-blindness)
- activation from the remote's OK button (`FocusableActionDetector` maps
  DPAD_CENTER, Enter and Space to `ActivateIntent`)
- scroll-into-view on focus, so arrowing along a rail pulls the strip with it

Each screen autofocuses its natural entry point, because if nothing is focused
the first arrow press goes nowhere and the app looks dead.

## Getting the catalogue in

Three operator-controlled routes, set in the wizard and changeable in Settings:

- **Folder scan** — point at a directory; video files are indexed, and
  release-scene noise is stripped from filenames
  (`The.Last.House.2026.1080p.x265.mkv` → *The Last House*, 2026).
- **JSON manifest** — a file the operator maintains, naming local paths or URLs
  they control.
- **Discover** (the compass in the nav rail) — browse the Internet Archive's
  public-domain feature-film collection and add titles straight to the library.
  These are real streams, legitimately redistributable, and they give an empty
  install something playable on day one.

`titles` and `episodes` each carry both `source_path` and `source_uri`, so
adding a remote source later is a code change, not a schema migration.

### Hosting your own films on the Internet Archive

Discover shows a second row, **Your uploads**, when Settings names an Archive
query. That lets an operator host their own openly-licensed films on
archive.org and have Movie Box list them beside the public-domain collection.

**The Archive is a public library, not private storage.** Everything uploaded
is world-readable, indexed, and effectively permanent. Upload only what may
lawfully be redistributed — your own productions, or works out of copyright.
Licensed commercial film does not belong there, and the consequence is not
abstract: items are removed on notice and every `source_uri` pointing at them
breaks in every customer's install at once.

Uploads use the Archive's S3-compatible API, with keys from
<https://archive.org/account/s3.php>:

```sh
# one film per item; --size-hint helps the Archive place a large upload
ia upload my-film-1927 my-film-1927.mp4 \
   --metadata="mediatype:movies" \
   --metadata="subject:theyemoviebox" \
   --metadata="licenseurl:https://creativecommons.org/publicdomain/mark/1.0/" \
   --size-hint=3221225472
```

Then set the query in **Settings → Your own uploads**:

```
subject:("theyemoviebox")
```

`uploader:("you@example.com")` works too and needs no tagging, but it puts
your email in an app that ships to customers and offers every upload rather
than the ones you chose. The tag is the better default.

Sizes, checked against the Archive's own guidance rather than assumed:

| | |
| --- | --- |
| single file, S3 API | no fixed cap; multipart above ~1 GB |
| single file, browser uploader | **2 GB** — this is a browser limit, not an API one |
| per item | keep under ~10 GB total |
| files per item | under ~100 |

So a 2–8 GB feature is fine through the API. The 2 GB figure that circulates
is the web upload form's, and is the reason to use the S3 API instead.

A blank query means the row is simply absent; the public-domain row is
unaffected either way.

## Artwork and metadata

A folder scan on its own yields grey cards with filenames on them, because a
video file carries no poster. Two things fill that in, in this order:

1. **Artwork already on the operator's disk.** `<video>.jpg` beside the file,
   `poster.jpg` for a one-film-per-folder library, or a `posters/` sibling
   directory. Whatever is found here always wins.
2. **TMDB**, if the operator has entered their own key in Settings. It fills
   only the fields still empty — poster, backdrop, year, rating, genres,
   synopsis — and downloads artwork into their own `artwork/` folder so the
   library still renders with the network down.

**No API key is bundled, and none ever should be.** A key shipped inside an APK
is extractable in about a minute, is shared by every install, and gets revoked
the moment one client hammers it — taking every other client's artwork down with
it. Keys are free from themoviedb.org. With no key, everything else works
identically; there is simply no enrichment.

Lookups are cached in `tmdb_cache`, **including misses**. A library of family
videos that TMDB has never heard of costs one request per file on the first
scan and none on any scan after it.

### On streaming current films

TMDB supplies metadata, not video. No legitimate API streams current commercial
films: those are licensed per title and per territory, and any endpoint offering
"all the latest movies" is redistributing someone else's work. A product built
on one cannot be sold to a named business, listed on Play, or defended when the
client is the one who receives the letter. So Movie Box plays what the operator
holds, plus the public-domain catalogue in Discover, and lists TMDB's trending
titles as *listings* — clearly marked as not in the library.

## Three places this diverges from the POS template

Documented because they are easy to copy wrong into the next multi-platform
product:

1. **Database factory is chosen at runtime.** The POS products call
   `databaseFactoryFfi` unconditionally, which is correct for Windows/Linux
   only. Android and iOS need the `sqflite` plugin. Getting this wrong compiles
   fine and throws on device.
2. **Storage is platform-aware.** The POS products write to a deliberately
   visible `%PUBLIC%\Theye` / `~/Theye` so a shopkeeper can find their own
   database. Sandboxed mobile rejects that; see `lib/config/theye_storage.dart`.
3. **`window_manager` is desktop-only** and guarded at every call site.

## Build

```bash
export PATH="$HOME/flutter/bin:$PATH"   # Flutter 3.38.3, pinned in .metadata
flutter pub get
flutter analyze && flutter test
flutter build linux --release
```

### Android

Needs the Android SDK with **platform 36** — Flutter 3.38.3 requires it, and
older platform images fail `flutter doctor`.

```bash
export ANDROID_HOME=/path/to/android-sdk
flutter build apk --release --split-per-abi
```

Always `--split-per-abi`. A universal APK is ~94 MB because media_kit bundles
libmpv for every architecture; split, an arm64 device downloads ~32 MB. Install
`app-arm64-v8a-release.apk` on an Android TV box or a modern phone.

CI builds these in `.github/workflows/build-android.yml`, which fails the build
if the leanback declarations ever go missing from the manifest — without them
the app does not appear on a TV home screen at all, and that is not something
you would notice until someone tried it on a television.

Verify a built APK yourself with:

```bash
$ANDROID_HOME/build-tools/36.0.0/aapt2 dump badging app-arm64-v8a-release.apk \
  | grep -E "leanback|touchscreen"
```

Expect `leanback-launchable-activity` and both features marked
`uses-feature-not-required`.

Playback uses `media_kit` (libmpv), not `video_player`, which has no Linux
implementation. On Linux this needs `libmpv-dev` at build time and `libmpv2` at
runtime.

`linux/CMakeLists.txt` sets `MIMALLOC_USE_STATIC_LIBS OFF`, which links the
system mimalloc rather than downloading and statically linking it at configure
time. See the comment there — reverting is one deleted line.

## Leaving a screen

Every pushed screen (Search, Settings, Discover, Detail, Player) takes
**Escape** or the remote's Back key, and shows a back arrow in its header.
Android TV's system Back would have covered the remote, but on Windows and
Linux there is no system back — see `lib/widgets/back_shortcut.dart`, including
why it uses a `FocusScope` rather than an autofocusing `Focus`.

## Verifying it on a TV

The acceptance test that matters is **navigating the whole app with a D-pad
only**, never touching a mouse or touchscreen. Every element must show focus and
no rail may trap it. Then play a title, exit part-way, reopen, and confirm
Continue Watching shows it at that point and resumes there.
