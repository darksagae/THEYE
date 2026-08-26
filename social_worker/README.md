# Social Worker

The half of Social Manager that has to be awake.

`social_manager/` composes, plans and validates. It cannot publish, and the
reasons are not architectural preference:

- **Instagram will not accept bytes.** `image_url` must be a URL Meta's own
  servers can fetch at the moment of the call. Signed URLs with short lifetimes,
  anything behind authentication and anything on the operator's own network all
  fail. There is no offline path.
- **A scheduled post is a promise about a time.** A desktop that is closed at
  6am cannot keep it.
- **Tokens die on their own.** An Instagram long-lived token lasts 60 days and
  can only be refreshed *while it is still alive*. Nothing on the operator's PC
  is awake to do that over a fortnight's holiday.

So there is a server. It is small — one Worker, one D1 database, one R2 bucket —
and it does three things: publish what is due, keep credentials alive, and hold
the tokens the desktop must not.

## What it publishes to

Facebook Pages and Instagram. YouTube and TikTok are later phases and still go
out through the desktop's clipboard hand-off.

Instagram is connected through **Instagram Login**, which needs no Facebook
Page. That is the default here rather than the usual Facebook-Login route
because Facebook was blocked in Uganda from January 2021 to June 2026 — a
Ugandan client's Page has had no audience for five and a half years, and
requiring one in order to post to Instagram would be solving a problem this
market does not have. Facebook Login is still supported, for publishing to a
Page.

## Two rules worth knowing before reading the code

**The cron is the polling loop.** Instagram publishing is two calls with an
indeterminate gap: create a container, wait for `status_code` to reach
`FINISHED`, publish it. Meta's own guidance is to poll "once per minute, for no
more than 5 minutes" — which is exactly the cron schedule. So a container sits
in its own state and gets one look per tick, and no invocation ever waits on
Meta. See `src/jobs.ts`.

**`refused` may be retried; `unknown` may not.** Meta answering "no" means
nothing was published. Meta *not* answering — a timeout, a 5xx, a 200 whose
body will not parse — means we do not know, and retrying is exactly how a client
gets the same thing posted twice. Instead the job moves to `unknown` and the
next tick reads the account's own timeline back to find out. `src/meta/http.ts`
is the only place that classification is made.

## Deploying it

The operator deploys their own worker into their own Cloudflare account. That
is what keeps every credential on infrastructure they control and out of both
the desktop database and this repository.

```bash
npm install

# 1. Create the database and the bucket
npx wrangler d1 create social          # put the id in wrangler.toml
npx wrangler r2 bucket create social-media
npx wrangler d1 execute social --remote --file=src/schema.sql

# 2. Give the bucket a public custom domain, then set MEDIA_PUBLIC_BASE in
#    wrangler.toml to it. Instagram fetches from this URL — if it is not
#    publicly readable, nothing will ever publish.

# 3. Secrets. Never in wrangler.toml.
npx wrangler secret put INSTALL_TOKEN         # invent one; the desktop needs it too
npx wrangler secret put META_APP_ID
npx wrangler secret put META_APP_SECRET
npx wrangler secret put INSTAGRAM_APP_ID
npx wrangler secret put INSTAGRAM_APP_SECRET
npx wrangler secret put PUBLIC_BASE_URL       # this worker's own URL

npx wrangler deploy
```

Then open `https://<your-worker>/connect/instagram` in a browser and sign in.

### The Meta app

Register an app at developers.facebook.com and leave it in **Development mode**.
In Development mode Meta grants every permission with no App Review, to users
holding a role on the app — and since it is the operator's own app and their own
Page, they are that user. This is what lets the whole thing work on day one
rather than after a two-to-six week review queue.

Meta's stated policy is that production apps should be in Live mode. This is
said here plainly rather than left implied: Development mode is a legitimate way
to run your own tooling on your own accounts, and it is **not** the path to
serving a hundred clients. That is phase 5.

Redirect URIs to register on the app:

```
https://<your-worker>/oauth/instagram/callback
https://<your-worker>/oauth/facebook/callback
```

## Running it here

```bash
npm test                    # 64 tests, no network, no workerd

npx wrangler d1 execute social --local --file=src/schema.sql
node test/fake-meta.mjs 8788 &
npx wrangler dev --port 8787 --test-scheduled \
  --var GRAPH_HOST:http://localhost:8788 \
  --var INSTAGRAM_GRAPH_HOST:http://localhost:8788

curl "http://localhost:8787/__scheduled?cron=*+*+*+*+*"   # fire a tick by hand
```

Firing a tick by hand rather than waiting a minute is what makes the end-to-end
run deterministic. `test/fake-meta.mjs` answers in the shapes Meta documents and
takes its instructions from the caption: a caption containing `slow` makes the
container report `IN_PROGRESS` twice first, `refuse` makes the publish fail, and
`vanish` publishes and then drops the connection without answering — which is
the case the reconcile path exists for.

## Known caveat: this has never talked to real Cloudflare or real Meta

There is no Cloudflare account and no Meta app in the environment this was
written in, so nothing here has been deployed and no real post has been made.
What *could* be checked without them, was:

- **64 unit tests**, including the double-post rules, run against a fake
  publisher and — for the claim-once guarantee — against real SQLite via
  `node:sqlite`, because a JavaScript fake returning `changes: 1` would be a
  test of the fake rather than of the SQL.
- **A full end-to-end run** under `wrangler dev` with local D1 and R2 against
  `test/fake-meta.mjs`: media uploaded to R2, a job enqueued, a container
  created on one tick, polled on the next, published on the third, and the
  outcome read back the way the desktop reads it.
- **The case that matters most**, driven and confirmed: a publish call that
  actually published and then dropped the connection produced **one** post, not
  two, and the worker recovered the real post id by reading the account back.

Expect a debugging round on first contact with the real Graph API anyway.
Report the endpoint and the exact error text and it can be fixed from there.
This is the same caveat, for the same reason, as `excel_pos/*/README.md` — where
the VBA has never met Excel.

## Files

| File | Holds |
|---|---|
| `src/index.ts` | the REST surface and the two cron entry points |
| `src/jobs.ts` | **the state machine.** Start here |
| `src/tick.ts` | one cron tick: claim, advance, record |
| `src/meta/http.ts` | the only place a failure becomes `refused` or `unknown` |
| `src/meta/publisher.ts` | container/publish for Instagram, feed/photos for a Page |
| `src/meta/oauth.ts` | both auth paths, and the day-50 refresh rule |
| `src/r2.ts` | upload and the retention sweep |
| `src/auth.ts` | the install token, compared in constant time |
| `src/schema.sql` | D1 |

## What it deliberately does not do

- **Facebook's own `scheduled_publish_time`.** Facebook can schedule for
  itself. Using it would mean two schedulers disagreeing about one queue.
- **Instagram carousels.** A different shape and a different limit — 50 posts a
  day rather than 100. Refused with a reason rather than quietly posting the
  first picture of five.
- **Video.** The rules — duration, codec, resolution, per-platform ceilings —
  are not written, and the desktop's media screen says so rather than claiming
  a video is fit to post.
- **Multi-tenancy.** One install, one worker.
