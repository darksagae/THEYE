import type {
  ChannelRow,
  Clock,
  JobRow,
  JobState,
  MetaResult,
  Publisher,
} from './types.js';
import { iso } from './types.js';

/**
 * The publishing state machine.
 *
 * ## The cron is the polling loop
 *
 * Instagram publishing is two calls with an indeterminate gap: create a media
 * container, wait for its `status_code` to reach `FINISHED`, then publish it.
 * The obvious implementation sleeps in between. On a Worker that is wrong — it
 * burns wall time against the invocation limit and turns one slow container
 * into a stuck tick.
 *
 * Meta's own guidance is to poll a container "once per minute, for no more
 * than 5 minutes". The cron trigger is `* * * * *`. So a container simply sits
 * in its own state and gets one look per tick, at most five, and no invocation
 * ever waits on anything.
 *
 * ```
 *  queued ──▶ container ──▶ publishing ──▶ sent      (Instagram)
 *  queued ─────────────────▶ publishing ──▶ sent     (Facebook: no container)
 *     │                          │
 *     │                          ├──▶ unknown ──▶ sent      (reconciled)
 *     │                          │           └──▶ failed    (demonstrably not posted)
 *     └──────────▶ failed ───────┘
 *                    └──▶ abandoned
 * ```
 *
 * There is deliberately **no `uploading` state.** Media reaches R2 through the
 * desktop's own `POST /v1/media` before a job is ever enqueued, so by the time
 * a job exists its media is already public. Uploading inside a one-minute tick
 * would put a large body on the critical path for no gain.
 *
 * ## Why `advance` returns a decision instead of writing
 *
 * Everything here is a pure function of a job row, a channel row and a clock.
 * It takes its Meta access as an interface. That is what lets the whole ladder
 * — including the double-post rules, which are the ones worth being sure about
 * — be tested in plain Node with a fake, rather than only inside workerd.
 */

/** What one tick decided to do with one job. */
export interface Decision {
  state: JobState;
  patch: Partial<JobRow>;
  /** Appended to `outcomes` for the desktop to read. Absent when nothing changed. */
  outcome?: { state: JobState; externalPostId: string; message: string };
}

/** Give up after this many publish attempts and say why. */
export const MAX_ATTEMPTS = 5;

/**
 * Meta's own recommended ceiling: "once per minute, for no more than 5
 * minutes". A container still `IN_PROGRESS` after this is not coming back, and
 * saying so beats a job that sits in the queue forever looking busy.
 */
export const MAX_CONTAINER_POLLS = 5;

/**
 * How many ticks to keep asking the platform whether an unknown publish landed
 * before concluding it did not.
 *
 * Three minutes rather than one: a post is visible on the account's own
 * timeline almost immediately, but "almost" is doing work there, and the cost
 * of concluding too early is the exact double post this whole mechanism
 * exists to prevent.
 */
export const MAX_RECONCILE_POLLS = 3;

/** 1 → 1 min, 2 → 5, 3 → 25, then capped at 60. Matches the desktop's `Backoff`. */
export function delayAfter(attempt: number): number {
  if (attempt < 1) return 0;
  let minutes = 1;
  for (let i = 1; i < attempt; i++) {
    minutes *= 5;
    if (minutes >= 60) return 60;
  }
  return minutes;
}

export function nextAttemptAt(attempt: number, from: Date): Date | null {
  if (attempt >= MAX_ATTEMPTS) return null;
  return new Date(from.getTime() + delayAfter(attempt) * 60_000);
}

/** A job is ready for a tick when it is due and not already finished. */
export function isDue(job: JobRow, now: Date): boolean {
  if (job.state === 'sent' || job.state === 'abandoned' || job.state === 'cancelled') {
    return false;
  }
  if (job.state === 'failed') {
    return job.next_attempt_at !== null && new Date(job.next_attempt_at) <= now;
  }
  if (job.state === 'queued') return new Date(job.scheduled_for) <= now;
  // container / publishing / unknown are mid-flight and get a look every tick.
  return true;
}

function fail(job: JobRow, now: Date, message: string): Decision {
  const attempts = job.attempts + 1;
  const next = nextAttemptAt(attempts, now);
  if (next === null) {
    return {
      state: 'abandoned',
      patch: {
        attempts,
        last_error: message,
        next_attempt_at: null,
        finished_at: iso(now),
      },
      outcome: {
        state: 'abandoned',
        externalPostId: '',
        message: `Gave up after ${attempts} attempts. ${message}`,
      },
    };
  }
  return {
    state: 'failed',
    patch: {
      attempts,
      last_error: message,
      next_attempt_at: iso(next),
    },
    outcome: { state: 'failed', externalPostId: '', message },
  };
}

function sent(job: JobRow, now: Date, externalId: string, note = ''): Decision {
  return {
    state: 'sent',
    patch: {
      external_post_id: externalId,
      finished_at: iso(now),
      last_error: '',
      next_attempt_at: null,
    },
    outcome: { state: 'sent', externalPostId: externalId, message: note },
  };
}

/** No change this tick. */
const hold = (state: JobState, patch: Partial<JobRow> = {}): Decision => ({
  state,
  patch,
});

/**
 * Advance one job by one tick.
 *
 * The rule that governs every branch: **`refused` may be retried, `unknown`
 * may not.** Meta answering "no" means nothing was published. Meta not
 * answering means we do not know, and the only honest move is to go and look.
 */
export async function advance(
  job: JobRow,
  channel: ChannelRow,
  /**
   * The **public R2 URLs** of this job's media, already resolved by the caller.
   *
   * Passed in rather than looked up here so that `advance` stays a function of
   * its arguments — and because what Meta needs is a URL its own servers can
   * fetch, which a media id is not. Handing Instagram anything else is the
   * mistake `test/jobs.test.ts` guards against by name.
   */
  mediaUrls: string[],
  publisher: Publisher,
  clock: Clock,
): Promise<Decision> {
  const now = clock.now();

  switch (job.state) {
    case 'failed': {
      // The backoff has elapsed. Resume where the work actually got to: a job
      // that already has a container must not build a second one, because the
      // container id IS its idempotency token.
      return hold(job.container_id ? 'publishing' : 'queued');
    }

    case 'queued': {
      if (channel.platform === 'instagram') {
        // Creating a container is the one Meta call that is safe to repeat on
        // an unknown outcome: an orphaned container is never published and
        // expires by itself in 24 hours. So this branch treats `unknown` as an
        // ordinary retry, and only `publishContainer` below gets the careful
        // treatment.
        const result = await publisher.createContainer(
          channel,
          job.caption,
          mediaUrls,
        );
        if (!result.ok) return fail(job, now, result.message);
        return hold('container', {
          container_id: result.value.containerId,
          container_polls: 0,
          last_error: '',
        });
      }

      // Facebook posts in one call, so this call is the dangerous one.
      const stamped = { attempted_at: iso(now) };
      const result = await publisher.publishDirect(
        channel,
        job.caption,
        mediaUrls,
      );
      return resolvePublish(job, now, result, stamped);
    }

    case 'container': {
      const result = await publisher.containerStatus(channel, job.container_id);
      if (!result.ok) {
        // Asking how a container is getting on changes nothing, so an
        // unanswered question is just a question to ask again.
        const polls = job.container_polls + 1;
        if (polls >= MAX_CONTAINER_POLLS) {
          return fail(job, now, `Could not read the container's status. ${result.message}`);
        }
        return hold('container', { container_polls: polls });
      }

      switch (result.value.status) {
        case 'FINISHED':
          return hold('publishing', { container_polls: job.container_polls });
        case 'PUBLISHED':
          // Somebody else published it — almost certainly an earlier attempt of
          // ours whose response never arrived. Reconcile rather than assume.
          return hold('unknown', { attempted_at: job.attempted_at ?? iso(now) });
        case 'IN_PROGRESS': {
          const polls = job.container_polls + 1;
          if (polls >= MAX_CONTAINER_POLLS) {
            return fail(
              job,
              now,
              'Instagram was still processing this after five minutes, which is ' +
                'the longest Meta asks anyone to wait.',
            );
          }
          return hold('container', { container_polls: polls });
        }
        case 'ERROR':
          return fail(job, now, 'Instagram could not process this media.');
        case 'EXPIRED':
          return fail(
            job,
            now,
            'The container was not published within 24 hours and has expired.',
          );
      }
    }

    case 'publishing': {
      const stamped = { attempted_at: iso(now) };
      const result = await publisher.publishContainer(channel, job.container_id);
      return resolvePublish(job, now, result, stamped);
    }

    case 'unknown': {
      // The heart of it. We made a publish call and never learned the outcome.
      // Ask the platform what is actually on the account.
      const since = new Date(job.attempted_at ?? job.created_at);
      const result = await publisher.reconcile(channel, job.caption, since);

      if (!result.ok) {
        const polls = job.reconcile_polls + 1;
        if (polls >= MAX_RECONCILE_POLLS) {
          return {
            state: 'abandoned',
            patch: {
              last_error: result.message,
              finished_at: iso(now),
              reconcile_polls: polls,
            },
            outcome: {
              state: 'abandoned',
              externalPostId: '',
              message:
                'This may or may not have posted, and the platform could not be ' +
                'reached to find out. Check the account before sending it again. ' +
                result.message,
            },
          };
        }
        return hold('unknown', { reconcile_polls: polls });
      }

      const found = result.value.found;
      if (found !== null) {
        return sent(
          job,
          now,
          found.externalId,
          'The publish call never answered, but the post is on the account.',
        );
      }

      const polls = job.reconcile_polls + 1;
      if (polls < MAX_RECONCILE_POLLS) {
        // Not there yet. It may still be settling; look again next tick rather
        // than posting a second copy of something that is on its way.
        return hold('unknown', { reconcile_polls: polls });
      }

      // Demonstrably not on the account after three looks. Safe to retry.
      const decision = fail(
        job,
        now,
        'The publish call never answered and the post is not on the account, ' +
          'so it will be tried again.',
      );
      return {
        ...decision,
        patch: { ...decision.patch, reconcile_polls: 0 },
      };
    }

    default:
      return hold(job.state);
  }
}

/**
 * Turn the result of a **dangerous** call — one that may have published — into
 * a decision.
 *
 * This is the only place `unknown` is handled, and it never retries.
 */
function resolvePublish(
  job: JobRow,
  now: Date,
  result: MetaResult<{ externalId: string }>,
  stamped: Partial<JobRow>,
): Decision {
  if (result.ok) {
    const decision = sent(job, now, result.value.externalId);
    return { ...decision, patch: { ...decision.patch, ...stamped } };
  }
  if (result.kind === 'refused') {
    const decision = fail(job, now, result.message);
    return { ...decision, patch: { ...decision.patch, ...stamped } };
  }
  return {
    state: 'unknown',
    patch: { ...stamped, last_error: result.message, reconcile_polls: 0 },
    outcome: {
      state: 'unknown',
      externalPostId: '',
      message:
        'The platform did not answer. Checking the account before trying ' +
        'again, so this cannot go out twice.',
    },
  };
}

/** The media ids stored on a job. The caller turns these into public URLs. */
export function mediaIdsOf(job: JobRow): string[] {
  return job.media_ids
    .split(',')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);
}
