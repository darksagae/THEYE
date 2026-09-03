# Social platforms: four APIs that each say no differently

Research for a social media manager covering Facebook, Instagram, YouTube and
TikTok. Written before any code, because three of the findings below change
what the product can be, and one of them changes which platforms are worth
building for at all.

The short version: **the platform that matters most in Uganda has the most
locked-down API, and the platform with the friendliest API reaches 1.8% of
Ugandans.** Everything else follows from that.

---

## Uganda is not the market these tools were built for

Every scheduler on the market — Buffer, Hootsuite, Later, Metricool — is built
for a market where Instagram is a primary channel and Facebook is a given.
Neither is true here. The Uganda Communications Commission's Q1 2026 report
(January–March), by subscriptions:

| Platform | Subscriptions | Note |
|---|---|---|
| TikTok | 10.8M | #1, ahead of WhatsApp |
| WhatsApp | 9.9M | not a publishing platform |
| YouTube | 6.5M | #3 |
| Snapchat | 2.8M | out of scope |
| Instagram | 1.4M | ~1.8% of the population |
| X | 0.7M | out of scope |
| **Facebook** | **not ranked** | **blocked since January 2021** |

Facebook was blocked in Uganda ahead of the January 2021 general election and
stayed blocked for five and a half years. It was reported unblocked on
**13 June 2026**, with no UCC statement confirming whether the restoration is
permanent or technical.

That has a consequence nobody building from a Western feature grid would
anticipate: **a Ugandan business's Facebook Page has had no domestic audience
since 2021.** Facebook stays in scope — it was asked for, Meta's two platforms
share a single integration so it is nearly free to support, and the diaspora
audience never went away — but it is not the anchor platform here, and a
product that led with it would be solving last decade's problem.

The order that follows the data is TikTok, then YouTube, then Facebook, then
Instagram. The order that follows the APIs is exactly the reverse.

## What each platform actually permits

| | Publishing | The gate | Hard limits |
|---|---|---|---|
| **TikTok** | Yes, conditionally | **Audit.** Also the `video.publish` scope must be approved | Unaudited: `SELF_ONLY` only, **5 users/24h**, accounts must *be* private. Audited: ~15 posts/creator/24h |
| **YouTube** | Yes | `youtube.upload` is a **sensitive** scope; unverified = **100-user lifetime cap** | **100 `videos.insert`/day**, 100 `search.list`/day, 10,000 units/day for everything else |
| **Instagram** | Yes | App Review for Live mode; **Development mode needs none** | **100 posts/24h**, professional accounts only, **JPEG only, ≤8MB, 4:5–1.91:1**, container expires in 24h |
| **Facebook** | **Pages only** | App Review + Business Verification, 2–6 weeks | Personal profiles are impossible and always will be |

### Instagram no longer needs a Facebook Page

Found while building phase 2, and it reorders the product for this market.

Meta now offers **two** ways to reach Instagram, and almost every tutorial
describes only the older one:

| | Instagram Login | Facebook Login |
|---|---|---|
| Scopes | `instagram_business_basic`, `instagram_business_content_publish` | `pages_manage_posts`, `pages_read_engagement` |
| A Facebook Page is | **not required** | required, and the Instagram account must be linked to it |
| Host | `graph.instagram.com` | `graph.facebook.com` |
| Reaches | Instagram | Instagram *and* Facebook Pages |

Given the table above this one — Facebook blocked in Uganda from January 2021
to June 2026 — **Instagram Login is the correct default here**, and routing
Instagram through a Facebook Page is solving a problem this market does not
have. A client with 1.4M-strong Instagram in reach should not be told to create
and maintain a Page that has had no audience for five and a half years in order
to use it.

Facebook Login is still needed, for the thing it is actually for: publishing to
a Page.

### Three things most write-ups still get wrong

**YouTube's quota changed in December 2025.** The widely repeated figure is
that `videos.insert` costs 1,600 units against a 10,000/day budget — six
uploads a day, and a quota-extension audit for anything more. That is no longer
how it works. The allocation is now **100 `videos.insert` calls a day** as its
own bucket, 100 `search.list` calls as another, and 10,000 units for everything
else. A hundred uploads a day is more than any SME will ever need. The most
frequently cited obstacle to building this has quietly disappeared.

**Instagram is 100 posts per 24 hours, not 25.** The 25 figure is from an older
version of the Content Publishing API and is still repeated everywhere.

**Instagram cannot be handed bytes.** `image_url` must point at something
Meta's own servers can fetch at the moment of the call. Signed URLs with short
TTLs, anything behind auth, anything on a LAN — all fail. This is the single
requirement that forces the product to have a hosting component, and it is the
reason a purely offline-first desktop app cannot post to Instagram at all.

The four are not symmetrical on this. TikTok accepts either `FILE_UPLOAD`
(chunked bytes) or `PULL_FROM_URL` (which needs the domain verified first).
YouTube takes a resumable byte upload. Facebook takes bytes. **Only Instagram
makes public hosting mandatory.**

### The cron interval and Meta's polling advice are the same number

Publishing to Instagram is two calls with an indeterminate gap: create a media
container, wait for `status_code` to reach `FINISHED`, then publish it. Meta's
own guidance is to **poll a container "once per minute, for no more than 5
minutes"**.

Cloudflare's finest cron granularity is one minute. So the polling loop and the
scheduler are the same loop, and a container needs no waiting, no sleeping and
no background task of its own — it sits in a state and gets one look per tick,
at most five. This is a small fact that removes a whole category of design
problem, and it is only visible if you read the two documents together.

### The Graph API version has to be configuration

**v25.0 is current** (released 18 February 2026). **v23.0 reached end of life
on 9 June 2026**, and **v26.0 is expected in September** — weeks from now. A
version compiled into a release is a release that breaks on Meta's schedule
rather than the operator's, so it is a variable, for the same reason the
per-platform limits are rows in a table.

Meta also **began retiring Post and Page reach, video impressions and story
impressions in June 2026**, replacing them with Media Views and Media Viewers.
That is the third metric rename in eighteen months, and the clearest possible
argument for `metrics` being one row per `(target, metric, moment)` rather than
a column per metric.

## Tokens, and why a server is not optional

| Platform | Access token | Refresh | Dies when |
|---|---|---|---|
| Facebook Page | `expires_at: 0` — no expiry of its own | re-derive from a fresh long-lived user token via `/me/accounts` | password change, app revoked, Page role removed |
| Facebook user (long-lived) | ~60 days | re-exchange | as above |
| YouTube | ~1 hour | refresh token, indefinite — **but only if the consent screen is published** | consent screen left on "Testing" revokes refresh tokens **every 7 days** |
| TikTok | **24 hours** | refresh token, 365 days | 365 days idle, or user revokes |

TikTok's access token lasting a day and YouTube's lasting an hour means
**something has to be awake to refresh them**. A desktop app closed over a
weekend comes back to dead credentials. That is a second, independent reason
the product needs a server component — it would need one even if nothing were
ever scheduled.

The Google "Testing" trap deserves naming because it fails silently and
weekly: an OAuth consent screen left on *Testing* with External user type has
its refresh tokens revoked every seven days. Nothing in the resulting error
says so. The operator must publish the consent screen to production —
unverified is fine — or scheduling dies every Sunday for reasons no log will
explain.

## The one thing that makes this shippable without waiting on anyone

Every platform gates publishing behind a corporate review that takes weeks and
sits entirely outside the code. Two of them have a documented way around it for
the case where the operator owns the app.

**Meta Development mode grants every permission with no App Review**, for users
holding an Administrator, Developer or Tester role on the app. If the operator
registers their own Meta app and is admin of their own Page — which is the
bring-your-own-credentials model, the same shape as the TMDB key in
`movie_box` — Facebook and Instagram publishing work on day one, unreviewed.
Meta's stated position is that production apps should be in Live mode; that is
worth saying plainly in the setup documentation rather than pretending
Development mode is the intended path.

**Google's equivalent** is to publish the consent screen and skip verification:
the operator sees an "unverified app" warning, clicks through it once, and is
capped at 100 users for the project's lifetime. For one business that is
irrelevant. For a hundred clients on a THEYE-owned project it is fatal.

**TikTok has no equivalent.** There is no configuration in which an unaudited
client posts publicly — the restriction is enforced server-side and ignores
whatever privacy parameter the request carries. TikTok publishing is genuinely
blocked on the audit, and it is the only one of the four that is. That the
blocked one is also Uganda's largest platform is the central awkwardness of
this product.

## Why this rather than Buffer

It has to be asked. Buffer's free tier is three channels and ten scheduled
posts each, and it is good software. A product that only schedules posts loses
to it on day one and deserves to.

The answer is not features. It is **the other twelve products**. A THEYE client
already has their catalogue, their menu, their term dates and their fee
deadlines in a SQLite file on the same machine. A social manager that composes
*from* that — this week's price list, today's menu, "results out on Friday" —
is something Buffer cannot do, because Buffer has never seen the stock table.

That integration is not the first thing to build and it is not designed here.
But it is the reason this is worth building rather than subscribing to, and the
schema should not foreclose it.

---

## What this means for the software

1. **There is a server.** Not a preference — Instagram will not accept bytes,
   and TikTok tokens expire daily. An offline-first desktop app alone cannot
   publish to two of the four platforms, ever.
2. **A post is not a row.** One composed idea fans out to N platform targets,
   each with its own caption, media, schedule, status and error. "Instagram
   published, TikTok failed, retry Instagram never" has to be expressible.
3. **Double-posting is the unforgivable failure.** A worker retrying after a
   timeout it never saw the response to will post twice, and that is the one
   error a client notices immediately. Every publish attempt carries an
   idempotency key.
4. **Validation belongs in the composer, not at 6am.** A PNG for Instagram, an
   over-length caption, a 9:16 cut queued to the wrong platform — all of it is
   knowable at compose time, and all of it is invisible at post time.
5. **Metric names are rows, not columns.** Meta deprecated `impressions`,
   `profile_views`, `website_clicks` and non-Reels `video_views` in Graph API
   v21 in January 2025 and folded them into a unified `views`. A table with an
   `impressions` column would today hold a column the platform no longer
   returns. Same reasoning as grade bands in the school products.
6. **The limits are data.** 100/24h, 100/day, ~15/day, 8MB, 4:5–1.91:1 — every
   one of these has moved in the last eighteen months. None of them belongs in
   a Dart constant.
7. **Say what is not connected, and why.** An unaudited TikTok connection
   should say *unaudited — posts will be private and only five accounts a day*,
   not fail with a generic error at 6am on a Monday.

## Where we stand

Phases 1 and 2 are built. `social_manager/` composes, plans and validates;
`social_worker/` publishes to Facebook Pages and Instagram on a one-minute
cron, holds the tokens and keeps them alive. YouTube and TikTok are still
clipboard hand-off.

**Neither has met the real thing.** There is no Cloudflare account and no Meta
app in the environment this was built in, so nothing has been deployed and no
real post has been made. What has been proved is the whole path against a fake
Graph API: media into R2, a job enqueued, a container created on one tick,
polled on the next, published on the third, and the outcome read back into the
desktop. Including the case that matters most — a publish call that published
and then dropped the connection produced **one** post, not two.

Worth stating what the repo did and did not bring to this:

- `shared/theye_pos` and `shared/theye_ui` contain **zero** networking, OAuth,
  secret storage, scheduling or background-job code. Grepped for `http`, `dio`,
  `HttpClient`, `apiKey`, `Timer.`, `Isolate` — no matches. All of that is
  net-new.
- `movie_box/lib/services/tmdb_client.dart` is the house pattern for anything
  online and should be followed: no key bundled, operator supplies it, 12s
  timeout, every failure degrades to null, results cached in SQLite including
  misses.
- `build/INTEGRATIONS/README.md` prescribes offline-first, cached,
  batch-sync-when-online, credentials never in git — written for exactly this
  situation and never yet exercised.
- Infrastructure already in hand: Cloudflare DNS for `7void.uk`, Vercel, Neon
  Postgres, GitHub.

On hosting, the choice is Cloudflare and the reason is concrete: **Vercel Hobby
cron jobs fire once a day with hour-level imprecision**, which cannot schedule
a post; Pro is $20/developer/month. Cloudflare Workers Cron Triggers do
one-minute granularity on the free plan, and R2 gives 10GB with **zero egress**
— which matters because Meta re-fetches Instagram media from that URL. DNS is
already there, so a public media host is a CNAME rather than a project.

## Backlog

1. ~~**Compose, plan, validate**~~ — **built.** Calendar, per-platform
   variants, media library, queue, all the limit checks. Needed no approval
   from anyone and is a usable product on its own.
2. ~~**The worker**~~ — **built.** Cloudflare Worker on a one-minute cron, R2
   for media, D1 for the queue and tokens.
3. ~~**Facebook + Instagram**~~ — **built.** Development mode, no review.
   Instagram through Instagram Login, so no Facebook Page is required.
4. **YouTube** — loopback OAuth, consent screen published unverified.
5. **TikTok** — built, shipped disabled, audit state visible in the UI. Submit
   the audit in parallel.
6. **THEYE-owned apps** — Meta App Review and Business Verification, Google
   verification, TikTok audit. Only worth starting once 3–5 have been proved on
   accounts we control.
7. **Compose from the other products** — the actual differentiator. Not first.

## Deliberately not planned

- **WhatsApp.** 9.9M Ugandan users and the obvious next question, but the
  Business API is a different product with a different approval path and
  per-message pricing. It gets its own research doc or nothing.
- **X, Snapchat, LinkedIn.** Snapchat has 2.8M Ugandan users and no publishing
  API worth the name; the other two are not where this market is.
- **Personal Facebook profiles.** Not a gap — Meta removed the capability and
  it is not coming back.
- **AI caption generation.** The composer is for a person.
- **Comment and DM inbox.** Real value, but it is a support tool rather than a
  publisher, and it roughly doubles the permission surface to be reviewed.

---

Sources:
[UCC Q1 2026 subscriptions](https://www.dignited.com/119612/tiktok-overtakes-whatsapp-as-ugandas-most-used-social-app-ucc-q1-2026-report-shows/)
· [Facebook unblocked, June 2026](https://www.pulse.ug/story/uganda-finally-unblocks-facebook-after-6-years-2026061306180735122)
· [TikTok content sharing guidelines — the audit rules](https://developers.tiktok.com/doc/content-sharing-guidelines)
· [TikTok Content Posting API — FILE_UPLOAD and PULL_FROM_URL](https://developers.tiktok.com/doc/content-posting-api-get-started)
· [TikTok user access token management](https://developers.tiktok.com/docs/en/oauth-user-access-token-management)
· [YouTube Data API quota costs](https://developers.google.com/youtube/v3/determine_quota_cost)
· [Google sensitive-scope verification](https://developers.google.com/identity/protocols/oauth2/production-readiness/sensitive-scope-verification)
· [Instagram content publishing](https://developers.facebook.com/docs/instagram-platform/content-publishing)
· [Instagram media reference — JPEG, 8MB, aspect ratio](https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media/)
· [Instagram insights and the v21 deprecations](https://developers.facebook.com/docs/instagram-platform/insights/)
· [Meta app modes — Development mode grants all permissions](https://developers.facebook.com/docs/development/build-and-test/app-modes/)
· [Meta access tokens](https://developers.facebook.com/docs/facebook-login/guides/access-tokens)
· [Cloudflare Workers pricing and cron triggers](https://developers.cloudflare.com/workers/platform/pricing/)
· [Cloudflare R2 pricing — zero egress](https://developers.cloudflare.com/r2/pricing/)
· [Vercel cron job usage and pricing](https://vercel.com/docs/cron-jobs/usage-and-pricing)
· [Buffer pricing, for the competitive floor](https://buffer.com/resources/social-media-scheduling-tools/)
· [Instagram API with Instagram Login — no Facebook Page required](https://developers.facebook.com/documentation/instagram-platform/instagram-api-with-instagram-login)
· [Business Login for Instagram — the OAuth endpoints and 60-day tokens](https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/business-login)
· [Refreshing an Instagram long-lived token — the 24-hour minimum age](https://developers.facebook.com/docs/instagram-platform/reference/refresh_access_token/)
· [Graph API changelog — v25.0 current, v23.0 end of life](https://developers.facebook.com/docs/graph-api/changelog)
· [Facebook Pages API — /feed and /photos](https://developers.facebook.com/docs/pages-api/posts)

**Last updated:** 2026-08-26
