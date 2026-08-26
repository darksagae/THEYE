import { afterEach, describe, expect, it, vi } from 'vitest';
import { call } from '../src/meta/http.js';

const parseId = (body: unknown) => {
  const id = (body as { id?: unknown }).id;
  return typeof id === 'string' ? { id } : null;
};

function respond(status: number, body: string) {
  vi.stubGlobal(
    'fetch',
    vi.fn(async () => new Response(body, { status })),
  );
}

afterEach(() => vi.unstubAllGlobals());

/**
 * The classifier is the safety boundary: `refused` may be retried and
 * `unknown` may not, so every one of these is really a test about whether the
 * same post can go out twice.
 */
describe('refused versus unknown', () => {
  it('reads a success', async () => {
    respond(200, JSON.stringify({ id: '17900000000000000' }));
    const result = await call('https://x.invalid', {}, parseId);
    expect(result).toEqual({ ok: true, value: { id: '17900000000000000' } });
  });

  it('treats a 4xx as refused — Meta looked at it and said no', async () => {
    respond(400, JSON.stringify({ error: { message: 'Invalid image', code: 100 } }));
    const result = await call('https://x.invalid', {}, parseId);
    expect(result).toMatchObject({ ok: false, kind: 'refused' });
    expect(result).toMatchObject({ message: 'Invalid image (code 100)' });
  });

  it('prefers the error text Meta wrote for a person', async () => {
    respond(
      400,
      JSON.stringify({
        error: { message: 'OAuthException', error_user_msg: 'Your session has expired.' },
      }),
    );
    const result = await call('https://x.invalid', {}, parseId);
    expect(result).toMatchObject({ message: 'Your session has expired.' });
  });

  it('treats a rate limit as a refusal, not a mystery', async () => {
    respond(429, JSON.stringify({ error: { message: 'Rate limited' } }));
    expect(await call('https://x.invalid', {}, parseId)).toMatchObject({ kind: 'refused' });
  });

  it("treats a 5xx as unknown — Meta's own error may have landed", async () => {
    respond(503, 'upstream unavailable');
    expect(await call('https://x.invalid', {}, parseId)).toMatchObject({ kind: 'unknown' });
  });

  it('treats a network failure as unknown', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new Error('connection reset');
      }),
    );
    expect(await call('https://x.invalid', {}, parseId)).toMatchObject({ kind: 'unknown' });
  });

  it('treats an unreadable 200 as unknown, not as a failure', async () => {
    // The one that looks like paranoia and is not. A 200 means it almost
    // certainly published; retrying it would post the same thing twice.
    respond(200, '<html>gateway</html>');
    const result = await call('https://x.invalid', {}, parseId);
    expect(result).toMatchObject({ ok: false, kind: 'unknown' });
  });

  it('treats a 200 missing the field we need as unknown for the same reason', async () => {
    respond(200, JSON.stringify({ something_else: true }));
    expect(await call('https://x.invalid', {}, parseId)).toMatchObject({ kind: 'unknown' });
  });
});
