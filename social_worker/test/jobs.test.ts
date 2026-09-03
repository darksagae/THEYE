import { describe, expect, it } from 'vitest';
import {
  advance,
  delayAfter,
  isDue,
  MAX_CONTAINER_POLLS,
  MAX_RECONCILE_POLLS,
  nextAttemptAt,
} from '../src/jobs.js';
import { channel, clockAt, dunno, FakePublisher, job, no, ok } from './fixtures.js';

const NOW = '2026-08-26T06:00:30.000Z';
const clock = clockAt(NOW);
const URLS = ['https://media.7void.uk/abc/latte.jpg'];

/** One tick, with the fake wired in. */
const tick = (j = job(), c = channel(), p = new FakePublisher(), urls = URLS) =>
  advance(j, c, urls, p, clock).then((d) => ({ decision: d, publisher: p }));

describe('the Instagram ladder crosses ticks', () => {
  it('creates a container rather than publishing on the first tick', async () => {
    const p = new FakePublisher();
    p.containerResults = [ok({ containerId: 'container-99' })];

    const { decision } = await tick(job(), channel(), p);

    expect(decision.state).toBe('container');
    expect(decision.patch.container_id).toBe('container-99');
    // Nothing has been published. That is the point of the two-step.
    expect(p.publishCalls).toBe(0);
  });

  it('hands Instagram the public R2 URL, never a local path', async () => {
    const p = new FakePublisher();
    p.containerResults = [ok({ containerId: 'c1' })];

    await tick(job({ media_ids: 'media-1' }), channel(), p, URLS);

    const call = p.calls.find((c) => c.method === 'createContainer');
    expect(call?.args[2]).toEqual(['https://media.7void.uk/abc/latte.jpg']);
  });

  it('waits while the container is IN_PROGRESS and publishes when FINISHED', async () => {
    const p = new FakePublisher();
    p.statusResults = [ok({ status: 'IN_PROGRESS' })];
    const waiting = await tick(job({ state: 'container', container_id: 'c1' }), channel(), p);
    expect(waiting.decision.state).toBe('container');
    expect(waiting.decision.patch.container_polls).toBe(1);

    const q = new FakePublisher();
    q.statusResults = [ok({ status: 'FINISHED' })];
    const ready = await tick(job({ state: 'container', container_id: 'c1' }), channel(), q);
    expect(ready.decision.state).toBe('publishing');
    // Still nothing published — FINISHED means ready, not done.
    expect(q.publishCalls).toBe(0);

    const r = new FakePublisher();
    r.publishResults = [ok({ externalId: '17900000000000000' })];
    const done = await tick(job({ state: 'publishing', container_id: 'c1' }), channel(), r);
    expect(done.decision.state).toBe('sent');
    expect(done.decision.patch.external_post_id).toBe('17900000000000000');
    expect(r.publishCalls).toBe(1);
  });

  it("gives up at Meta's own five-minute ceiling and names the reason", async () => {
    const p = new FakePublisher();
    p.statusResults = [ok({ status: 'IN_PROGRESS' })];

    const { decision } = await tick(
      job({ state: 'container', container_id: 'c1', container_polls: MAX_CONTAINER_POLLS - 1 }),
      channel(),
      p,
    );

    expect(decision.state).toBe('failed');
    expect(decision.patch.last_error).toContain('five minutes');
  });

  it('fails an EXPIRED container with the reason Meta gives', async () => {
    const p = new FakePublisher();
    p.statusResults = [ok({ status: 'EXPIRED' })];
    const { decision } = await tick(job({ state: 'container', container_id: 'c1' }), channel(), p);
    expect(decision.state).toBe('failed');
    expect(decision.patch.last_error).toContain('24 hours');
  });
});

describe('never post twice', () => {
  it('does not retry a publish whose outcome is unknown', async () => {
    const p = new FakePublisher();
    p.publishResults = [dunno('The request to Meta timed out with no reply.')];

    const { decision } = await tick(job({ state: 'publishing', container_id: 'c1' }), channel(), p);

    // NOT 'failed'. A failed job goes round again, and going round again after
    // a timeout is exactly how the same post appears twice.
    expect(decision.state).toBe('unknown');
    expect(decision.patch.attempted_at).toBe(NOW);
    expect(p.publishCalls).toBe(1);
  });

  it('reconciles an unknown outcome to sent when the post is on the account', async () => {
    const p = new FakePublisher();
    p.reconcileResults = [ok({ found: { externalId: '17911111111111111' } })];

    const { decision } = await tick(
      job({ state: 'unknown', container_id: 'c1', attempted_at: '2026-08-26T05:59:00.000Z' }),
      channel(),
      p,
    );

    expect(decision.state).toBe('sent');
    expect(decision.patch.external_post_id).toBe('17911111111111111');
    // The whole point: it recovered the real id without publishing again.
    expect(p.publishCalls).toBe(0);
  });

  it('only retries once the platform has said the post is not there, three times', async () => {
    // Looks once, twice — still holding, still not publishing.
    for (const polls of [0, 1]) {
      const p = new FakePublisher();
      p.reconcileResults = [ok({ found: null })];
      const { decision } = await tick(
        job({ state: 'unknown', reconcile_polls: polls, attempted_at: NOW }),
        channel(),
        p,
      );
      expect(decision.state).toBe('unknown');
      expect(p.publishCalls).toBe(0);
    }

    // Third look, still nothing on the account. Now a retry is safe.
    const p = new FakePublisher();
    p.reconcileResults = [ok({ found: null })];
    const { decision } = await tick(
      job({ state: 'unknown', reconcile_polls: MAX_RECONCILE_POLLS - 1, attempted_at: NOW }),
      channel(),
      p,
    );
    expect(decision.state).toBe('failed');
    expect(decision.patch.reconcile_polls).toBe(0);
    expect(decision.patch.last_error).toContain('not on the account');
  });

  it('abandons rather than guessing when the platform cannot be read at all', async () => {
    const p = new FakePublisher();
    p.reconcileResults = [dunno('Instagram is unreachable.')];

    const { decision } = await tick(
      job({ state: 'unknown', reconcile_polls: MAX_RECONCILE_POLLS - 1, attempted_at: NOW }),
      channel(),
      p,
    );

    expect(decision.state).toBe('abandoned');
    expect(decision.outcome?.message).toContain('Check the account');
    expect(p.publishCalls).toBe(0);
  });

  it('reuses the container after a backoff instead of building a second one', async () => {
    const withContainer = await tick(job({ state: 'failed', container_id: 'c1' }));
    expect(withContainer.decision.state).toBe('publishing');

    const without = await tick(job({ state: 'failed', container_id: '' }));
    expect(without.decision.state).toBe('queued');
  });

  it('treats an unknown container creation as an ordinary retry', async () => {
    // Safe, and worth stating: an orphaned container is never published and
    // expires by itself in 24 hours. Only the publish call is dangerous.
    const p = new FakePublisher();
    p.containerResults = [dunno('Timed out.')];
    const { decision } = await tick(job(), channel(), p);
    expect(decision.state).toBe('failed');
  });
});

describe('Facebook, which has no container', () => {
  const page = channel({
    platform: 'facebook',
    auth_path: 'facebook_login',
    external_id: '10000000000',
    handle: 'NakawaCoffeeHouse',
  });

  it('publishes in one call and skips the container states', async () => {
    const p = new FakePublisher();
    p.directResults = [ok({ externalId: '10000000000_2222' })];

    const { decision } = await tick(job(), page, p);

    expect(decision.state).toBe('sent');
    expect(decision.patch.external_post_id).toBe('10000000000_2222');
    expect(p.calls.some((c) => c.method === 'createContainer')).toBe(false);
  });

  it('does not retry its one dangerous call on an unknown outcome either', async () => {
    const p = new FakePublisher();
    p.directResults = [dunno('Connection reset.')];
    const { decision } = await tick(job(), page, p);
    expect(decision.state).toBe('unknown');
  });
});

describe('refusals retry under backoff', () => {
  it('retries a refusal and names it', async () => {
    const p = new FakePublisher();
    p.publishResults = [no('The media is a PNG. Instagram accepts JPEG only.')];

    const { decision } = await tick(job({ state: 'publishing', container_id: 'c1' }), channel(), p);

    expect(decision.state).toBe('failed');
    expect(decision.patch.attempts).toBe(1);
    expect(decision.patch.last_error).toContain('JPEG only');
  });

  it('abandons after the attempt cap, with the count in the message', async () => {
    const p = new FakePublisher();
    p.publishResults = [no('Still refused.')];

    const { decision } = await tick(
      job({ state: 'publishing', container_id: 'c1', attempts: 4 }),
      channel(),
      p,
    );

    expect(decision.state).toBe('abandoned');
    expect(decision.outcome?.message).toContain('5 attempts');
  });

  it('spaces attempts 1, 5, 25 then 60 minutes apart', () => {
    expect([1, 2, 3, 4, 5].map(delayAfter)).toEqual([1, 5, 25, 60, 60]);
    expect(nextAttemptAt(5, new Date(NOW))).toBeNull();
  });
});

describe('what a tick will pick up', () => {
  const now = new Date(NOW);

  it('leaves a job whose time has not come', () => {
    expect(isDue(job({ scheduled_for: '2026-08-27T06:00:00.000Z' }), now)).toBe(false);
    expect(isDue(job({ scheduled_for: '2026-08-26T05:00:00.000Z' }), now)).toBe(true);
  });

  it('leaves a failed job until its backoff has elapsed', () => {
    expect(isDue(job({ state: 'failed', next_attempt_at: '2026-08-26T06:05:00.000Z' }), now)).toBe(false);
    expect(isDue(job({ state: 'failed', next_attempt_at: '2026-08-26T05:59:00.000Z' }), now)).toBe(true);
  });

  it('never picks up a job that is over', () => {
    for (const state of ['sent', 'abandoned', 'cancelled'] as const) {
      expect(isDue(job({ state }), now)).toBe(false);
    }
  });

  it('always looks at a job that is mid-flight', () => {
    for (const state of ['container', 'publishing', 'unknown'] as const) {
      expect(isDue(job({ state }), now)).toBe(true);
    }
  });
});
