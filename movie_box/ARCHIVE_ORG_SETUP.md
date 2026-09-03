# Using Internet Archive as the catalogue store — the $0 start

The decision, for now: host the films on **Internet Archive** (archive.org). It
is free, needs no card, and Movie Box can already play from it. This is the
launch-cheap stage of `STORAGE_AND_UPLOADS.md` — graduate to Backblaze B2 +
Cloudflare when free hosting stops being enough (see *When to move on*).

## The one rule that decides everything

**Upload only films you own or have licensed, or that are public domain.**

Internet Archive is a public library, not a private locker. Everything uploaded
is world-visible and world-downloadable, and the Archive removes infringing
uploads. For Luganda content that means the film has to come from the person who
holds the rights — the VJ whose translation it is, or the producer — with their
permission, on a licence or revenue-share. It does not mean pulling files off
another streaming site. Content taken that way is exactly what gets removed, and
it takes the account with it.

## How a film gets from you to a viewer

Three stages. Only the middle one is new; the app already handles the ends.

```
  you                     archive.org                    Movie Box
  ───                     ───────────                    ─────────
  upload film    ──▶   stores it, derives a      ──▶   manifest lists the
  (own/licensed)       streamable copy, gives           download URL as "uri";
                       it a permanent URL               the app plays it
```

### 1 · Upload the film

**One at a time (web):** sign in at archive.org → **Upload** → drop the `.mp4`
in → fill title, description, year, and set language to *Luganda* → choose the
*Movies* mediatype. The Archive then, on its own:

- makes a smaller streamable derivative (so it plays on a slow line),
- generates a thumbnail,
- gives the item a permanent page and a direct file URL.

**Many at once (the `ia` command-line tool):** for a whole batch, the Archive's
official `ia` uploader is the tool — it uploads a folder of films with their
metadata in one run, instead of the web form fifty times. Get the free S3-style
keys from `archive.org/account/s3.php`, then upload with `ia upload`. This is
the bulk path when you have more than a handful of titles.

### 2 · Know the three URLs each item has

For an item whose identifier is, say, `luganda-film-example`:

| URL | What it is |
|---|---|
| `archive.org/details/luganda-film-example` | the human page (browse/watch in a browser) |
| `archive.org/download/luganda-film-example/<file>.mp4` | **the direct video URL — this is the one Movie Box needs** |
| `archive.org/metadata/luganda-film-example` | JSON listing the derived files, if you need to find the exact filename |

The download URL is the same shape `ArchiveOrgSource.resolve()` builds for
Discover titles, so the player treats your uploads identically.

### 3 · List it in a manifest — the route into the app

Discover will **not** show your uploads (it only searches the global
`feature_films` collection). Your titles come in through the **JSON manifest**
instead, which needs no code change. In the setup wizard / Settings, set the
catalogue source to **Manifest** and point it at a `.json` file shaped like
this — the keys are exactly what `catalogue_import.dart` reads:

```json
{
  "titles": [
    {
      "name": "Ekyalo",
      "year": 2024,
      "synopsis": "A short description shown on the detail screen.",
      "genres": ["Drama", "Luganda"],
      "poster": "https://archive.org/services/img/ekyalo-2024",
      "uri": "https://archive.org/download/ekyalo-2024/ekyalo.mp4"
    }
  ]
}
```

Field notes, from the importer:

- **`uri`** — the `archive.org/download/...` link. This is what makes the title
  play. (Its sibling `path` is for a local file instead; use one or the other.)
- **`name`** is the only truly required field; a blank one is skipped.
- **`poster`** — the Archive's own thumbnail service,
  `archive.org/services/img/<identifier>`, works as a poster URL. Leave it out
  and, if a TMDB key is set, TMDB fills the artwork; with no key the card falls
  back to the title text.
- **`year`** must be a number (`2024`, not `"2024"`).
- A malformed entry is counted and skipped, not fatal — one bad line in a long
  manifest is a warning, not a failed import.

Keep the manifest as one file you maintain. Adding a film later is a new entry
plus a re-import; it is not a code change or a schema migration — that is what
the `source_uri` column was carried from the first schema to allow.

## The honest limits — why this is the *start*, not the finish

| Limit | Consequence | When it bites |
|---|---|---|
| Everything is **public** | No paywall — anyone can watch and download the file directly | The day you want to charge for access |
| **US-based, not a CDN** | Streaming to Uganda can buffer; you can't put Cloudflare in front to speed it up (it's their server) | As soon as smooth playback matters |
| **No SLA** | An item can be slow, or removed if a rights claim lands | Anytime — so keep your own copy of every master |
| Best for **free / promotional** titles | Great for a free tier and public-domain films; wrong for premium locked content | When the catalogue becomes the product |

Keep the original file of every film you upload. Internet Archive is where a
copy lives for free, not your only copy.

## When to move on

Move a title (or the whole catalogue) to **Backblaze B2 + Cloudflare** when any
of these is true: you want to **charge** for it, playback **buffering** in
Uganda is hurting, or you simply want files you fully control. The path is in
`STORAGE_AND_UPLOADS.md` — B2 at ~$6/month per 1,000 films, free egress through
Cloudflare's free plan. Because titles are addressed by `uri`, moving one is
editing a manifest line from an `archive.org` URL to your B2/Cloudflare URL —
the app does not change.

## Do this today

1. Confirm you have permission (or public domain) for each film. Nothing else
   starts until this is true.
2. Create the free archive.org account; upload 2–3 Luganda titles by hand to
   learn the flow.
3. Copy each item's `archive.org/download/.../file.mp4` URL into a manifest
   like the one above.
4. In Movie Box, set catalogue source = Manifest, point it at that file, import.
5. Watch one on a real device — confirm it plays and seeks — before uploading
   the rest with `ia`.

## A possible later convenience (not needed now)

If hand-maintaining a manifest becomes the bottleneck, one small change would
let Discover show *your* films too: `ArchiveOrgSource.browse()` currently hard-
codes `collection:(feature_films)`; pointing it at your own uploader or a
collection you create (e.g. `uploader:(<your account>)`) would surface your
uploads in the same browse-and-add screen. It is a real option, but it is a code
change and the manifest works today — so it is noted here, not done.
