import { afterEach, describe, expect, it, vi } from 'vitest';
import { MetaPublisher } from '../src/meta/publisher.js';
import { channel } from './fixtures.js';

const config = {
  host: 'https://graph.facebook.com',
  instagramHost: 'https://graph.instagram.com',
  version: 'v25.0',
};
const publisher = new MetaPublisher(config);
const JPEG = 'https://media.7void.uk/abc/latte.jpg';

/** Captures what was sent and answers with `body`. */
function intercept(body: unknown, status = 200) {
  const seen: { url: string; method: string; form: Record<string, string> }[] = [];
  vi.stubGlobal(
    'fetch',
    vi.fn(async (url: string, init: RequestInit) => {
      const form: Record<string, string> = {};
      if (init.body instanceof URLSearchParams) {
        for (const [k, v] of init.body) form[k] = v;
      }
      seen.push({ url: String(url), method: init.method ?? 'GET', form });
      return new Response(JSON.stringify(body), { status });
    }),
  );
  return seen;
}

afterEach(() => vi.unstubAllGlobals());

describe('which host a channel talks to', () => {
  it('uses graph.instagram.com for an Instagram Login account', async () => {
    const seen = intercept({ id: 'c1' });
    await publisher.createContainer(channel(), 'hello', [JPEG]);
    expect(seen[0]?.url).toContain('https://graph.instagram.com/v25.0/17841400000000000/media');
  });

  it('uses graph.facebook.com for an account connected through a Page', async () => {
    // The same platform, a different auth path. Which host to call follows how
    // the account was connected, not what it is.
    const seen = intercept({ id: 'c1' });
    await publisher.createContainer(
      channel({ auth_path: 'facebook_login' }),
      'hello',
      [JPEG],
    );
    expect(seen[0]?.url).toContain('https://graph.facebook.com/v25.0/');
  });

  it('pins the version rather than following whatever is newest', async () => {
    const seen = intercept({ id: 'c1' });
    await publisher.createContainer(channel(), 'hello', [JPEG]);
    expect(seen[0]?.url).toContain('/v25.0/');
  });
});

describe('what Instagram is sent', () => {
  it('passes image_url and the caption to the container', async () => {
    const seen = intercept({ id: 'container-1' });
    const result = await publisher.createContainer(channel(), 'Fresh beans.', [JPEG]);

    expect(result).toEqual({ ok: true, value: { containerId: 'container-1' } });
    expect(seen[0]?.form).toMatchObject({ image_url: JPEG, caption: 'Fresh beans.' });
  });

  it('refuses a post with no media before any call is made', async () => {
    const seen = intercept({});
    const result = await publisher.createContainer(channel(), 'text only', []);
    expect(result).toMatchObject({ ok: false, kind: 'refused' });
    expect(seen).toHaveLength(0);
  });

  it('refuses a carousel rather than quietly posting only the first picture', async () => {
    // Carousels are a different shape and a different limit — 50 a day rather
    // than 100. Posting one of five images and calling it done would be worse
    // than saying no.
    const seen = intercept({});
    const result = await publisher.createContainer(channel(), 'three', [JPEG, JPEG, JPEG]);
    expect(result).toMatchObject({ ok: false, kind: 'refused' });
    expect(result).toMatchObject({ message: expect.stringContaining('carousel') });
    expect(seen).toHaveLength(0);
  });

  it('publishes by creation_id, which is what makes a retry safe', async () => {
    const seen = intercept({ id: '17900000000000000' });
    const result = await publisher.publishContainer(channel(), 'container-1');
    expect(result).toEqual({ ok: true, value: { externalId: '17900000000000000' } });
    expect(seen[0]?.form).toMatchObject({ creation_id: 'container-1' });
    expect(seen[0]?.url).toContain('/media_publish');
  });

  it('reads a container status', async () => {
    intercept({ status_code: 'IN_PROGRESS' });
    const result = await publisher.containerStatus(channel(), 'container-1');
    expect(result).toEqual({ ok: true, value: { status: 'IN_PROGRESS' } });
  });
});

describe('what a Facebook Page is sent', () => {
  const page = channel({
    platform: 'facebook',
    auth_path: 'facebook_login',
    external_id: '10000000000',
  });

  it('posts a photo to /photos when there is an image', async () => {
    const seen = intercept({ id: '999', post_id: '10000000000_999' });
    const result = await publisher.publishDirect(page, 'Fresh beans.', [JPEG]);

    expect(seen[0]?.url).toContain('/10000000000/photos');
    expect(seen[0]?.form).toMatchObject({ url: JPEG, caption: 'Fresh beans.' });
    // post_id, not id: the post is what a reader sees, the photo is a detail.
    expect(result).toEqual({ ok: true, value: { externalId: '10000000000_999' } });
  });

  it('posts text to /feed when there is not', async () => {
    // Instagram cannot do this at all. Facebook can, and refusing it here
    // would be inventing a restriction the platform does not have.
    const seen = intercept({ id: '10000000000_1000' });
    const result = await publisher.publishDirect(page, 'Closed on Monday.', []);

    expect(seen[0]?.url).toContain('/10000000000/feed');
    expect(seen[0]?.form).toMatchObject({ message: 'Closed on Monday.' });
    expect(result).toMatchObject({ ok: true });
  });

  it('never asks Facebook to schedule for itself', async () => {
    // Facebook supports scheduled_publish_time. Using it would mean two
    // schedulers disagreeing about one queue.
    const seen = intercept({ id: '1' });
    await publisher.publishDirect(page, 'later', [JPEG]);
    expect(seen[0]?.form['scheduled_publish_time']).toBeUndefined();
    expect(seen[0]?.form['published']).toBeUndefined();
  });
});

describe('reconciling an unknown outcome', () => {
  it('finds the post by its exact caption and returns the real id', async () => {
    intercept({
      data: [
        { id: '17900000000000001', caption: 'Something else', timestamp: '' },
        { id: '17900000000000002', caption: 'Fresh beans.', timestamp: '' },
      ],
    });

    const result = await publisher.reconcile(
      channel(),
      'Fresh beans.',
      new Date('2026-08-26T06:00:00.000Z'),
    );

    expect(result).toEqual({ ok: true, value: { found: { externalId: '17900000000000002' } } });
  });

  it('reports an empty timeline as "not there", which is an answer', async () => {
    intercept({ data: [] });
    const result = await publisher.reconcile(channel(), 'Fresh beans.', new Date());
    // Not an error. This is precisely what makes a retry safe.
    expect(result).toEqual({ ok: true, value: { found: null } });
  });

  it('reports an unreadable timeline as unknown, which is not an answer', async () => {
    intercept({ nonsense: true });
    const result = await publisher.reconcile(channel(), 'Fresh beans.', new Date());
    expect(result).toMatchObject({ ok: false, kind: 'unknown' });
  });

  it('reads a Page feed rather than a media edge for Facebook', async () => {
    const seen = intercept({ data: [{ id: '1_2', message: 'Fresh beans.' }] });
    const result = await publisher.reconcile(
      channel({ platform: 'facebook', auth_path: 'facebook_login', external_id: '1' }),
      'Fresh beans.',
      new Date(),
    );
    expect(seen[0]?.url).toContain('/1/feed');
    expect(result).toMatchObject({ ok: true, value: { found: { externalId: '1_2' } } });
  });

  it('looks back a minute further than the attempt, for clock skew', async () => {
    const seen = intercept({ data: [] });
    const at = new Date('2026-08-26T06:00:00.000Z');
    await publisher.reconcile(channel(), 'x', at);
    const since = Number(new URL(seen[0]!.url).searchParams.get('since'));
    expect(since).toBe(Math.floor(at.getTime() / 1000) - 60);
  });
});
