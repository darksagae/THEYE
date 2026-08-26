import type { Clock, ChannelRow, JobRow, Publisher } from './types.js';
import { iso } from './types.js';
import { advance, isDue, mediaIdsOf } from './jobs.js';
import {
  rederivePageToken,
  refreshFacebook,
  refreshInstagram,
  refreshVerdict,
  type OAuthConfig,
} from './meta/oauth.js';

/**
 * One cron tick: claim what is due, advance it one step, record what happened.
 *
 * The pure decision-making lives in `jobs.ts`. This is the part that touches
 * D1, kept separate so the rules can be tested without a database and this can
 * stay short enough to read.
 */

/** How long a claim is held before another tick may take the job back. */
const LEASE_SECONDS = 90;

/**
 * How many jobs one tick will take on.
 *
 * A minute is a long time and Workers are quick, but a tick that tried to
 * publish two hundred posts would run into the invocation limit and leave the
 * last of them in an unknown state — the one state this design works hardest
 * to avoid. Anything not reached is simply picked up by the next tick, sixty
 * seconds later.
 */
const BATCH = 25;

export interface TickDeps {
  db: D1Database;
  publisher: Publisher;
  clock: Clock;
  mediaPublicBase: string;
}

export interface TickReport {
  looked: number;
  advanced: number;
  states: Record<string, number>;
}

export async function runJobsTick(deps: TickDeps): Promise<TickReport> {
  const now = deps.clock.now();
  const report: TickReport = { looked: 0, advanced: 0, states: {} };

  const { results } = await deps.db
    .prepare(
      `SELECT * FROM jobs
        WHERE state NOT IN ('sent', 'abandoned', 'cancelled')
        ORDER BY scheduled_for
        LIMIT ?`,
    )
    .bind(BATCH)
    .all<JobRow>();

  for (const job of results ?? []) {
    report.looked++;
    if (!isDue(job, now)) continue;
    if (!(await claim(deps.db, job, now))) continue;

    const channel = await deps.db
      .prepare('SELECT * FROM channels WHERE id = ?')
      .bind(job.channel_id)
      .first<ChannelRow>();

    if (channel === null) {
      await apply(deps.db, job, 'abandoned', {
        last_error: 'The account this was aimed at is no longer connected.',
        finished_at: iso(now),
      });
      await record(deps.db, job, 'abandoned', '', 'The account is no longer connected.', now);
      continue;
    }

    // A dead credential is waited out, not failed.
    //
    // The alternative — letting it burn through five attempts and abandon — is
    // wrong for the case that actually happens: somebody's token lapsed while
    // they were away, and they will reconnect on Monday. A post that goes out
    // late is recoverable. One that was abandoned at 3am on Saturday is not.
    //
    // The lease is released so nothing is stuck, and the reason is recorded
    // once rather than every minute, because a queue that logs the same line
    // 1,440 times a day is a queue nobody reads.
    if (channel.state === 'dead') {
      const message =
        `This is waiting because ${channel.handle || channel.platform} needs to ` +
        'be connected again. It will go out once it is.';
      await apply(deps.db, job, job.state, { last_error: message });
      if (job.last_error !== message) {
        await record(deps.db, job, 'waiting', '', message, now);
      }
      continue;
    }

    const mediaUrls = await resolveMediaUrls(deps, job);
    const decision = await advance(job, channel, mediaUrls, deps.publisher, deps.clock);

    await apply(deps.db, job, decision.state, decision.patch);
    if (decision.outcome !== undefined) {
      await record(
        deps.db,
        job,
        decision.outcome.state,
        decision.outcome.externalPostId,
        decision.outcome.message,
        now,
      );
    }
    report.advanced++;
    report.states[decision.state] = (report.states[decision.state] ?? 0) + 1;
  }

  return report;
}

/**
 * Take a job, or find out somebody else already has.
 *
 * The whole double-publish guard at this layer is one conditional UPDATE. Two
 * ticks racing — a slow one that overran and the next one starting — both run
 * this, and SQLite decides: exactly one of them reports a changed row. The
 * loser does nothing rather than publishing a second copy.
 *
 * `meta.changes === 1` is the check. Reading the row first and then updating it
 * would reintroduce exactly the race this closes.
 */
async function claim(db: D1Database, job: JobRow, now: Date): Promise<boolean> {
  const until = new Date(now.getTime() + LEASE_SECONDS * 1000);
  const result = await db
    .prepare(
      `UPDATE jobs SET lease_until = ?
        WHERE id = ? AND (lease_until IS NULL OR lease_until < ?)`,
    )
    .bind(iso(until), job.id, iso(now))
    .run();
  return result.meta.changes === 1;
}

async function apply(
  db: D1Database,
  job: JobRow,
  state: string,
  patch: Partial<JobRow>,
): Promise<void> {
  const columns = Object.keys(patch);
  const sets = ['state = ?', 'lease_until = NULL', ...columns.map((c) => `${c} = ?`)];
  const values: unknown[] = [state, ...columns.map((c) => patch[c as keyof JobRow] ?? null)];
  await db
    .prepare(`UPDATE jobs SET ${sets.join(', ')} WHERE id = ?`)
    .bind(...values, job.id)
    .run();
}

/**
 * Append what happened, for the desktop to read back.
 *
 * Append-only. An outcome is a fact about a moment, and rewriting one would let
 * a desktop that was closed at the time miss a transition entirely.
 */
async function record(
  db: D1Database,
  job: JobRow,
  state: string,
  externalPostId: string,
  message: string,
  now: Date,
): Promise<void> {
  await db
    .prepare(
      `INSERT INTO outcomes (job_id, target_id, state, external_post_id, message, at)
       VALUES (?, ?, ?, ?, ?, ?)`,
    )
    .bind(job.id, job.target_id, state, externalPostId, message, iso(now))
    .run();
}

/**
 * Media ids become the **public URLs** Meta will fetch from.
 *
 * This is the join that makes Instagram possible at all: `image_url` has to be
 * somewhere Meta's own servers can reach, and a path on the operator's PC is
 * not.
 */
async function resolveMediaUrls(deps: TickDeps, job: JobRow): Promise<string[]> {
  const ids = mediaIdsOf(job);
  if (ids.length === 0) return [];
  const placeholders = ids.map(() => '?').join(',');
  const { results } = await deps.db
    .prepare(`SELECT id, key FROM media WHERE id IN (${placeholders})`)
    .bind(...ids)
    .all<{ id: string; key: string }>();

  const byId = new Map((results ?? []).map((r) => [r.id, r.key]));
  // Kept in the order the operator chose, not the order SQLite returned them.
  return ids
    .map((id) => byId.get(id))
    .filter((key): key is string => key !== undefined)
    .map((key) => `${deps.mediaPublicBase.replace(/\/+$/, '')}/${key}`);
}

// ------------------------------------------------------------------- tokens

export interface RefreshReport {
  checked: number;
  refreshed: number;
  died: number;
}

/**
 * Keep the credentials alive.
 *
 * Runs on the same one-minute tick as the jobs, which sounds excessive for
 * something measured in days — but `refreshVerdict` answers "not due yet" for
 * almost every account almost every time, and the cost of that is one row read.
 * The alternative, a daily check, has a 24-hour window in which a token can die
 * unnoticed.
 */
export async function runTokenRefresh(
  db: D1Database,
  config: OAuthConfig,
  clock: Clock,
): Promise<RefreshReport> {
  const now = clock.now();
  const report: RefreshReport = { checked: 0, refreshed: 0, died: 0 };

  const { results } = await db
    .prepare("SELECT * FROM channels WHERE state != 'dead'")
    .all<ChannelRow>();

  for (const channel of results ?? []) {
    report.checked++;
    const verdict = refreshVerdict(channel, now);

    if (verdict.action === 'skip') continue;

    if (verdict.action === 'mark-dead') {
      await db
        .prepare("UPDATE channels SET state = 'dead', last_error = ? WHERE id = ?")
        .bind(verdict.reason, channel.id)
        .run();
      report.died++;
      continue;
    }

    const result =
      channel.platform === 'instagram'
        ? await refreshInstagram(config, channel)
        : await refreshFacebook(config, channel);

    if (!result.ok) {
      // Not marked dead. A refresh that failed today has ten days of margin to
      // succeed tomorrow, which is the entire point of refreshing early.
      await db
        .prepare("UPDATE channels SET state = 'expiring', last_error = ? WHERE id = ?")
        .bind(result.message, channel.id)
        .run();
      continue;
    }

    const expires = new Date(now.getTime() + result.value.expiresIn * 1000);

    // Instagram's refresh returns the credential that publishes. Facebook's
    // returns the long-lived *user* token, which does not — the Page token has
    // to be re-derived from it. Writing the user token straight into
    // `access_token` would leave a channel that reports healthy and cannot
    // post, which is the worst of both.
    let accessToken = result.value.token;
    let parentToken = channel.parent_token;

    if (channel.platform === 'facebook') {
      parentToken = result.value.token;
      const page = await rederivePageToken(config, parentToken, channel.external_id);
      if (!page.ok) {
        await db
          .prepare("UPDATE channels SET parent_token = ?, state = 'expiring', last_error = ? WHERE id = ?")
          .bind(parentToken, page.message, channel.id)
          .run();
        continue;
      }
      accessToken = page.value.token;
    }

    await db
      .prepare(
        `UPDATE channels
            SET access_token = ?, parent_token = ?, expires_at = ?,
                last_refreshed = ?, state = 'connected', last_error = ''
          WHERE id = ?`,
      )
      .bind(accessToken, parentToken, iso(expires), iso(now), channel.id)
      .run();
    report.refreshed++;
  }

  return report;
}
