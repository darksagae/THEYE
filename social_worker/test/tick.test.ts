import { describe, expect, it } from 'vitest';
import { runJobsTick } from '../src/tick.js';
import { sweep } from '../src/r2.js';
import { clockAt, FakePublisher, ok } from './fixtures.js';
import { fakeD1, fakeR2 } from './fake-d1.js';

const NOW = '2026-08-26T06:00:30.000Z';
const clock = clockAt(NOW);
const PUBLIC = 'https://media.7void.uk';

function seeded() {
  const db = fakeD1();
  db.raw.exec(`
    INSERT INTO channels (id, platform, auth_path, external_id, handle,
                          access_token, issued_at, expires_at)
    VALUES ('chan-1', 'instagram', 'instagram_login', '178414', 'nakawacoffee',
            'tok', '2026-07-01T00:00:00.000Z', '2026-09-30T00:00:00.000Z');
    INSERT INTO media (id, key, filename, content_type, bytes, uploaded_at)
    VALUES ('media-1', 'media-1/latte.jpg', 'latte.jpg', 'image/jpeg', 1024,
            '2026-08-20T00:00:00.000Z');
    INSERT INTO jobs (id, target_id, channel_id, caption, media_ids,
                      scheduled_for, state, created_at, idempotency_key)
    VALUES ('job-1', 7, 'chan-1', 'Fresh beans.', 'media-1',
            '2026-08-26T06:00:00.000Z', 'queued', '2026-08-25T00:00:00.000Z', 'key-1');
  `);
  return db;
}

describe('a job claimed twice publishes once', () => {
  it('lets exactly one of two concurrent ticks take the job', async () => {
    const db = seeded();
    const a = new FakePublisher();
    const b = new FakePublisher();
    // Both ticks are scripted to be able to create a container. If both claimed
    // the job, both would call — and the second would throw for calling more
    // times than scripted, which is also a failure.
    a.containerResults = [ok({ containerId: 'c-a' })];
    b.containerResults = [ok({ containerId: 'c-b' })];

    const [first, second] = await Promise.all([
      runJobsTick({ db, publisher: a, clock, mediaPublicBase: PUBLIC }),
      runJobsTick({ db, publisher: b, clock, mediaPublicBase: PUBLIC }),
    ]);

    const worked = a.calls.length + b.calls.length;
    expect(worked).toBe(1);
    expect(first.advanced + second.advanced).toBe(1);

    const row = db.raw.prepare('SELECT state, container_id FROM jobs WHERE id = ?').get('job-1');
    expect(row).toMatchObject({ state: 'container' });
  });

  it('releases the lease so the next tick can carry on', async () => {
    const db = seeded();
    const p = new FakePublisher();
    p.containerResults = [ok({ containerId: 'c1' })];
    await runJobsTick({ db, publisher: p, clock, mediaPublicBase: PUBLIC });

    const row = db.raw.prepare('SELECT lease_until FROM jobs WHERE id = ?').get('job-1');
    expect(row).toMatchObject({ lease_until: null });

    const q = new FakePublisher();
    q.statusResults = [ok({ status: 'FINISHED' })];
    const report = await runJobsTick({ db, publisher: q, clock, mediaPublicBase: PUBLIC });
    expect(report.advanced).toBe(1);
  });
});

describe('a tick joins media ids to public URLs', () => {
  it('gives Meta the R2 URL built from the object key', async () => {
    const db = seeded();
    const p = new FakePublisher();
    p.containerResults = [ok({ containerId: 'c1' })];

    await runJobsTick({ db, publisher: p, clock, mediaPublicBase: PUBLIC });

    expect(p.calls[0]?.args[2]).toEqual(['https://media.7void.uk/media-1/latte.jpg']);
  });

  it('waits for a dead account rather than burning the post', async () => {
    // The case this is really about: a token lapsed on Friday and nobody is
    // back until Monday. Abandoning at 3am on Saturday would be unrecoverable;
    // waiting is not.
    const db = seeded();
    db.raw.exec("UPDATE channels SET state = 'dead'");

    const report = await runJobsTick({
      db,
      publisher: new FakePublisher(),
      clock,
      mediaPublicBase: PUBLIC,
    });

    expect(report.advanced).toBe(0);
    const row = db.raw
      .prepare('SELECT state, attempts, lease_until FROM jobs WHERE id = ?')
      .get('job-1');
    expect(row).toMatchObject({ state: 'queued', attempts: 0, lease_until: null });

    const outcome = db.raw.prepare('SELECT message FROM outcomes').get() as { message: string };
    expect(outcome.message).toContain('connected again');
  });

  it('does not repeat the waiting notice every minute', async () => {
    const db = seeded();
    db.raw.exec("UPDATE channels SET state = 'dead'");
    const deps = { db, publisher: new FakePublisher(), clock, mediaPublicBase: PUBLIC };

    await runJobsTick(deps);
    await runJobsTick(deps);
    await runJobsTick(deps);

    const rows = db.raw.prepare('SELECT COUNT(*) AS n FROM outcomes').get() as { n: number };
    expect(rows.n).toBe(1);
  });
});

describe('outcomes are appended for the desktop to read', () => {
  it('records the transition, not just the final state', async () => {
    const db = seeded();
    db.raw.exec("UPDATE jobs SET state = 'publishing', container_id = 'c1'");

    const p = new FakePublisher();
    p.publishResults = [ok({ externalId: '17999' })];
    await runJobsTick({ db, publisher: p, clock, mediaPublicBase: PUBLIC });

    const rows = db.raw.prepare('SELECT * FROM outcomes ORDER BY id').all() as {
      target_id: number;
      state: string;
      external_post_id: string;
    }[];
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ target_id: 7, state: 'sent', external_post_id: '17999' });
  });
});

describe('the media sweep', () => {
  it('keeps media a live job still needs, however old', async () => {
    const db = seeded();
    const bucket = fakeR2();
    bucket.objects.set('media-1/latte.jpg', new ArrayBuffer(8));

    const result = await sweep(bucket, db, 1, new Date(NOW));

    expect(result.deleted).toBe(0);
    expect(bucket.objects.size).toBe(1);
  });

  it('removes media once every job using it is over and retention has passed', async () => {
    const db = seeded();
    db.raw.exec("UPDATE jobs SET state = 'sent'");
    const bucket = fakeR2();
    bucket.objects.set('media-1/latte.jpg', new ArrayBuffer(8));

    const result = await sweep(bucket, db, 1, new Date(NOW));

    expect(result.deleted).toBe(1);
    expect(bucket.objects.size).toBe(0);
  });

  it('keeps media inside the retention window even when the job is done', async () => {
    // A job that ended `unknown` and was reconciled can still be retried, and a
    // retry needs the URL to still resolve.
    const db = seeded();
    db.raw.exec("UPDATE jobs SET state = 'sent'");
    db.raw.exec("UPDATE media SET uploaded_at = '2026-08-26T05:00:00.000Z'");
    const bucket = fakeR2();
    bucket.objects.set('media-1/latte.jpg', new ArrayBuffer(8));

    const result = await sweep(bucket, db, 7, new Date(NOW));

    expect(result.deleted).toBe(0);
  });
});
