# Social Manager — Proposal

**Status:** 🔨 Phase 1 built — composes and plans; nothing publishes yet
**Created:** 2026-08-26
**Updated:** 2026-08-26

A desktop app plus a small hosted worker that plans, schedules and publishes to
Facebook Pages, Instagram, YouTube and TikTok. Product #13.

The research is [`build/RESEARCH/social-platforms.md`](../../RESEARCH/social-platforms.md)
and it should be read first, because three of its findings decide the shape of
this and one of them decides whether it is worth building at all.

## Why it is not a till

The other twelve products are offline-first SQLite desktop applications. A shop
with no internet still sells. A school with no internet still marks a register.

This one cannot be that, and the reasons are specific rather than
architectural taste:

- **Instagram will not accept bytes.** `image_url` must be a URL Meta's own
  servers can fetch at the moment of the call. There is no offline path.
- **TikTok access tokens last 24 hours** and YouTube's last an hour. A machine
  that is off over a weekend comes back to dead credentials with nothing to
  refresh them.
- **A scheduled post is a promise about a time.** A desktop app that is closed
  at 6am cannot keep it.

So there is a server. It is small — a Cloudflare Worker on a one-minute cron,
R2 for media, D1 for the queue — but pretending it is not needed would produce
a scheduler that silently does not schedule.

## Why not just use Buffer

Buffer's free tier is three channels and ten scheduled posts each, and it is
good. A product that only schedules loses to it.

The answer is **the other twelve products**. A THEYE client already has their
catalogue, their menu, their term dates and their fee deadlines in a SQLite
file on the same machine. Composing a post *from* that — this week's price
list, today's menu, "results out on Friday" — is something Buffer structurally
cannot do, because Buffer has never seen the stock table.

That is not the first thing to build. It is the reason to build at all, and the
schema carries a nullable `source_product` / `source_table` / `source_row_id`
from the start so it is not a migration later.

## The awkward fact

Uganda's platform ranking is the reverse of the one these tools assume.

| | Uganda | API |
|---|---|---|
| TikTok | 10.8M — #1 | Most locked down. Unaudited clients post **privately only**, 5 users/24h |
| YouTube | 6.5M | Workable. 100 uploads/day since the December 2025 quota change |
| Facebook | blocked Jan 2021 – Jun 2026 | Pages only, App Review + Business Verification |
| Instagram | 1.4M — 1.8% | Friendliest API. Smallest audience |

**The platform that matters most has the most locked-down API.** TikTok
publishing is genuinely blocked on an audit — it is the only one of the four
with no workaround, and the restriction is enforced server-side regardless of
what the request asks for.

All four are in scope, because all four were asked for and because Meta's two
share one integration. But the build order follows what can ship, not what
ranks highest, and TikTok ships disabled with its audit state visible in the UI
rather than failing with a generic error on a Monday morning.

## What ships without waiting on anyone

Every platform gates publishing behind a corporate review measured in weeks.
Two have a documented path around it when the operator owns the app:

- **Meta Development mode grants every permission with no App Review**, for
  users with a role on the app. The operator registers their own Meta app and
  is admin of their own Page — the same bring-your-own-key shape as the TMDB
  key in `movie_box` — and Facebook and Instagram work on day one.
- **Google**: publish the consent screen, skip verification, accept the warning
  and a 100-user lifetime cap. Fine for one business.

So the plan is bring-your-own-credentials first, a THEYE-owned reviewed app
later, designed so the switch is a configuration change rather than a rewrite.

## What it does

Phase 1 is built and is the whole of what exists today. It composes, plans and
validates. **It does not publish** — there is no worker yet, so a scheduled
post is a plan, and the app says so on the queue screen in as many words rather
than showing a status that implies a machine is waiting to act on it.

- **Dashboard** — what goes out today, what failed, what needs attention.
- **Calendar** — a month at a time, coloured by platform. The screen it gets
  opened for.
- **Composer** — write once, then per-platform variants. Live counters against
  the real limits, and it **refuses to schedule what the platform will refuse**:
  a PNG for Instagram, an over-length caption, a 9:16 cut aimed at the wrong
  place. Catching that at compose time rather than at 6am is the point.
- **Media library** with a per-platform fitness column. Video is listed as
  *not checked yet* rather than as passing, because the video rules — duration,
  codec, resolution — are not written.
- **Queue** — what is planned and when, under a banner saying plainly that
  nothing here publishes on its own yet.
- **Connections** — per-platform token state: `connected`, `expiring`, `dead`.
  No table in the schema can hold a token; there is a test that asserts it.

Still to come, in the order the phases run:

- **Publishing**, once the Cloudflare Worker exists (phase 2). Until then the
  hand-off is manual: open the platform's own composer with the caption ready.
- **Analytics** — per post and per account. It needs the worker to fetch it and
  its own permission scope on top of publishing, so it follows rather than
  ships with the first cut.

## The rules worth testing

Same bar as every other product here — domain rules as pure functions:

- **Fan-out and roll-up.** Four targets, two sent, one failed, one queued is
  `partly_sent`, never `sent`.
- **Idempotency.** The same target published twice with the same key produces
  one external post id. Double-posting is the one failure a client notices
  immediately and never forgives.
- **Per-platform validation** from a `policy` table, not constants — every one
  of these limits has moved in the last eighteen months.
- **Rolling daily caps**, which is how Instagram actually counts.
- **Backoff and abandonment** with the reason named, never retried forever.
- **Token state.** Expiring in under 24h reports `expiring`, so the dashboard
  warns before the weekend rather than after it.

## What it deliberately does not do

- **WhatsApp**, despite 9.9M Ugandan users — different API, different approval
  path, per-message pricing. Its own research doc or nothing.
- **Personal Facebook profiles.** Meta removed the capability; it is not a gap.
- **AI caption generation.** The composer is for a person.
- **Comment and DM inbox.** Real value, but a support tool rather than a
  publisher, and it roughly doubles the permission surface to be reviewed.
