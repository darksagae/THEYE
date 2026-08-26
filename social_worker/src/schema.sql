-- Social Manager's worker database (Cloudflare D1).
--
-- D1 is SQLite, so this is deliberately close to the desktop's own schema —
-- but it is NOT a copy of it, and the difference is the point. The desktop
-- holds the operator's whole publishing history and no credentials. This holds
-- the credentials, and only the work still in flight.
--
-- Run with:
--   npx wrangler d1 execute social --local  --file=src/schema.sql
--   npx wrangler d1 execute social --remote --file=src/schema.sql

-- One connected account. THIS is where a token lives, and the only place.
--
-- `access_token` is stored rather than hashed because it has to be replayed to
-- Meta; there is no version of this that keeps the token unreadable and still
-- publishes. What is achievable is that it lives on infrastructure the operator
-- controls, never crosses to the desktop, and never enters a git repository.
CREATE TABLE IF NOT EXISTS channels (
  id             TEXT PRIMARY KEY,
  platform       TEXT NOT NULL,          -- 'facebook' | 'instagram'
  auth_path      TEXT NOT NULL,          -- 'instagram_login' | 'facebook_login'
  external_id    TEXT NOT NULL,          -- IG user id, or Page id
  handle         TEXT NOT NULL DEFAULT '',
  display_name   TEXT NOT NULL DEFAULT '',
  access_token   TEXT NOT NULL,
  -- The credential BEHIND the page token. A Facebook Page token does not
  -- expire, but the long-lived user token it was derived from does, and when
  -- that dies the page token stops working with no warning of its own.
  parent_token   TEXT NOT NULL DEFAULT '',
  issued_at      TEXT NOT NULL,
  expires_at     TEXT,                   -- null = does not expire on its own
  last_refreshed TEXT,
  state          TEXT NOT NULL DEFAULT 'connected',  -- connected|expiring|dead
  last_error     TEXT NOT NULL DEFAULT '',
  UNIQUE(platform, external_id)
);

-- A piece of media in R2, and the public URL Meta will fetch it from.
CREATE TABLE IF NOT EXISTS media (
  id           TEXT PRIMARY KEY,
  key          TEXT NOT NULL,            -- the R2 object key
  filename     TEXT NOT NULL DEFAULT '',
  content_type TEXT NOT NULL DEFAULT '',
  bytes        INTEGER NOT NULL DEFAULT 0,
  uploaded_at  TEXT NOT NULL,
  -- Set once every job referencing this object has finished. The daily sweep
  -- only deletes objects that are both released and past the retention window,
  -- so a reconcile can still re-read a URL Meta may not have fetched yet.
  released_at  TEXT
);

-- The work. One row per platform target, mirroring the desktop's `targets`.
--
-- `state` is the ladder in src/jobs.ts. `lease_until` is what makes claiming
-- a job atomic, and `container_id` is Instagram's own idempotency token.
CREATE TABLE IF NOT EXISTS jobs (
  id               TEXT PRIMARY KEY,
  -- The desktop's target id. Carried so an outcome can be applied back to the
  -- right row without the worker knowing anything else about the desktop.
  target_id        INTEGER NOT NULL,
  -- Deliberately NOT `ON DELETE CASCADE`. Cascading would mean disconnecting
  -- an account silently deleted everything queued to it, and the desktop would
  -- be left showing posts it thinks are scheduled with nothing behind them.
  -- A job outliving its channel is a state worth reporting, not hiding.
  channel_id       TEXT NOT NULL REFERENCES channels(id),
  caption          TEXT NOT NULL DEFAULT '',
  media_ids        TEXT NOT NULL DEFAULT '',   -- comma-separated media.id
  scheduled_for    TEXT NOT NULL,
  state            TEXT NOT NULL DEFAULT 'queued',
  attempts         INTEGER NOT NULL DEFAULT 0,
  next_attempt_at  TEXT,
  lease_until      TEXT,
  container_id     TEXT NOT NULL DEFAULT '',
  container_polls  INTEGER NOT NULL DEFAULT 0,
  -- Kept apart from container_polls on purpose. They count different things
  -- for different reasons, and one column doing both is how a ceiling ends
  -- up applying to the wrong loop.
  reconcile_polls  INTEGER NOT NULL DEFAULT 0,
  external_post_id TEXT NOT NULL DEFAULT '',
  -- The moment the publish call was made, so a reconcile knows which window of
  -- the account's own timeline to read back.
  attempted_at     TEXT,
  last_error       TEXT NOT NULL DEFAULT '',
  created_at       TEXT NOT NULL,
  finished_at      TEXT,
  -- The desktop's key. Enqueuing the same target and time twice is one job,
  -- which is what stops a flaky desktop connection becoming two posts.
  idempotency_key  TEXT NOT NULL,
  UNIQUE(idempotency_key)
);

CREATE INDEX IF NOT EXISTS idx_jobs_due ON jobs(state, scheduled_for);
CREATE INDEX IF NOT EXISTS idx_jobs_lease ON jobs(lease_until);

-- What the desktop polls. Append-only: an outcome is a fact about a moment,
-- and rewriting one would let the desktop miss a transition it never saw.
CREATE TABLE IF NOT EXISTS outcomes (
  id               INTEGER PRIMARY KEY AUTOINCREMENT,
  job_id           TEXT NOT NULL,
  target_id        INTEGER NOT NULL,
  state            TEXT NOT NULL,
  external_post_id TEXT NOT NULL DEFAULT '',
  message          TEXT NOT NULL DEFAULT '',
  at               TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_outcomes_id ON outcomes(id);
