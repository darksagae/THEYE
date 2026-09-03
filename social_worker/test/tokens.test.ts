import { describe, expect, it } from 'vitest';
import {
  MIN_TOKEN_AGE_HOURS,
  REFRESH_WHEN_REMAINING_UNDER_DAYS,
  refreshVerdict,
} from '../src/meta/oauth.js';
import { channel } from './fixtures.js';

const now = new Date('2026-08-26T06:00:00.000Z');
const daysFromNow = (n: number) =>
  new Date(now.getTime() + n * 86_400_000).toISOString();
const hoursAgo = (n: number) =>
  new Date(now.getTime() - n * 3_600_000).toISOString();

describe('refresh early, at day 50 of 60', () => {
  it('refreshes a token with under ten days left', () => {
    const verdict = refreshVerdict(
      channel({ issued_at: hoursAgo(50 * 24), expires_at: daysFromNow(9) }),
      now,
    );
    expect(verdict.action).toBe('refresh');
  });

  it('leaves a token with plenty of life alone', () => {
    const verdict = refreshVerdict(
      channel({ issued_at: hoursAgo(30 * 24), expires_at: daysFromNow(30) }),
      now,
    );
    expect(verdict).toEqual({ action: 'skip', reason: 'Not due yet.' });
  });

  it('skips a token Meta is too young to refresh', () => {
    // Without this the worker would try every minute for a day and log a
    // failure every time.
    const verdict = refreshVerdict(
      channel({ issued_at: hoursAgo(MIN_TOKEN_AGE_HOURS - 1), expires_at: daysFromNow(2) }),
      now,
    );
    expect(verdict.action).toBe('skip');
    expect(verdict).toMatchObject({ reason: expect.stringContaining('24 hours old') });
  });

  it('marks an expired token dead and never tries to refresh it', () => {
    // Meta cannot refresh an expired token. Retrying forever would hide the
    // one thing the operator has to be told: sign in again.
    const verdict = refreshVerdict(
      channel({ issued_at: hoursAgo(70 * 24), expires_at: daysFromNow(-1) }),
      now,
    );
    expect(verdict.action).toBe('mark-dead');
    expect(verdict).toMatchObject({ reason: expect.stringContaining('by hand') });
  });

  it('leaves a credential with no expiry of its own alone', () => {
    const verdict = refreshVerdict(channel({ expires_at: null }), now);
    expect(verdict.action).toBe('skip');
  });

  it('counts age from the last refresh, not from first connection', () => {
    // A token refreshed an hour ago is an hour old however long ago the
    // account was first connected.
    const verdict = refreshVerdict(
      channel({
        issued_at: hoursAgo(60 * 24),
        last_refreshed: hoursAgo(1),
        expires_at: daysFromNow(5),
      }),
      now,
    );
    expect(verdict.action).toBe('skip');
  });

  it('gives a real ten days of margin', () => {
    expect(REFRESH_WHEN_REMAINING_UNDER_DAYS).toBe(10);
  });
});
