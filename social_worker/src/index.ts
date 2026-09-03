import { authorised } from './auth.js';
import { MetaPublisher } from './meta/publisher.js';
import {
  completeFacebookLogin,
  completeInstagramLogin,
  facebookAuthorizeUrl,
  instagramAuthorizeUrl,
  type ConnectedAccount,
  type OAuthConfig,
} from './meta/oauth.js';
import { sweep, upload } from './r2.js';
import { runJobsTick, runTokenRefresh } from './tick.js';
import { iso, systemClock } from './types.js';

export interface Env {
  DB: D1Database;
  MEDIA: R2Bucket;

  GRAPH_VERSION: string;
  GRAPH_HOST: string;
  INSTAGRAM_GRAPH_HOST: string;
  INSTAGRAM_AUTH_HOST: string;
  MEDIA_PUBLIC_BASE: string;
  MEDIA_RETENTION_DAYS: string;

  INSTALL_TOKEN: string;
  META_APP_ID: string;
  META_APP_SECRET: string;
  INSTAGRAM_APP_ID: string;
  INSTAGRAM_APP_SECRET: string;
  PUBLIC_BASE_URL: string;
}

/** Largest media body accepted, matching Instagram's own 8MB image ceiling. */
const MAX_UPLOAD_BYTES = 8 * 1024 * 1024;

const json = (body: unknown, status = 200): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });

const oops = (message: string, status: number): Response =>
  json({ error: message }, status);

function oauthConfig(env: Env): OAuthConfig {
  return {
    host: env.GRAPH_HOST,
    instagramHost: env.INSTAGRAM_GRAPH_HOST,
    instagramAuthHost: env.INSTAGRAM_AUTH_HOST,
    version: env.GRAPH_VERSION,
    metaAppId: env.META_APP_ID,
    metaAppSecret: env.META_APP_SECRET,
    instagramAppId: env.INSTAGRAM_APP_ID,
    instagramAppSecret: env.INSTAGRAM_APP_SECRET,
    publicBaseUrl: env.PUBLIC_BASE_URL,
  };
}

function publisherFor(env: Env): MetaPublisher {
  return new MetaPublisher({
    host: env.GRAPH_HOST,
    instagramHost: env.INSTAGRAM_GRAPH_HOST,
    version: env.GRAPH_VERSION,
  });
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname;
    const now = systemClock.now();

    // Browser-facing. Not bearer-protected — a redirect from Meta cannot carry
    // a header — so these are guarded by `state` and by Meta only redirecting
    // to the URL registered on the app.
    if (path === '/connect/instagram') {
      return Response.redirect(
        instagramAuthorizeUrl(oauthConfig(env), crypto.randomUUID()),
        302,
      );
    }
    if (path === '/connect/facebook') {
      return Response.redirect(
        facebookAuthorizeUrl(oauthConfig(env), crypto.randomUUID()),
        302,
      );
    }
    if (path === '/oauth/instagram/callback') {
      return handleCallback(env, url, 'instagram', now);
    }
    if (path === '/oauth/facebook/callback') {
      return handleCallback(env, url, 'facebook', now);
    }

    if (!path.startsWith('/v1/')) return oops('No such route.', 404);
    if (!authorised(request, env.INSTALL_TOKEN)) {
      return oops('This worker does not recognise that install token.', 401);
    }

    if (path === '/v1/health') {
      return json({
        ok: true,
        graphVersion: env.GRAPH_VERSION,
        // Said plainly so the desktop's Worker screen can warn rather than the
        // operator discovering it when a post silently goes nowhere.
        mediaPublicBase: env.MEDIA_PUBLIC_BASE,
        at: iso(now),
      });
    }

    if (path === '/v1/channels' && request.method === 'GET') {
      const { results } = await env.DB.prepare(
        `SELECT id, platform, auth_path, external_id, handle, display_name,
                expires_at, state, last_error
           FROM channels ORDER BY platform, handle`,
      ).all();
      return json({ channels: results ?? [] });
    }

    if (path === '/v1/media' && request.method === 'POST') {
      return handleUpload(request, env, now);
    }

    if (path === '/v1/jobs' && request.method === 'POST') {
      return handleEnqueue(request, env, now);
    }

    if (path.startsWith('/v1/jobs/') && request.method === 'DELETE') {
      return handleCancel(env, path.slice('/v1/jobs/'.length), now);
    }

    if (path === '/v1/outcomes' && request.method === 'GET') {
      const since = Number(url.searchParams.get('since') ?? '0');
      const { results } = await env.DB.prepare(
        'SELECT * FROM outcomes WHERE id > ? ORDER BY id LIMIT 200',
      )
        .bind(Number.isFinite(since) ? since : 0)
        .all();
      return json({ outcomes: results ?? [] });
    }

    return oops('No such route.', 404);
  },

  /**
   * Both crons land here and `event.cron` tells them apart.
   *
   * The minute one is the product. The daily one only sweeps R2, because
   * walking the whole media index sixty times an hour to usually delete
   * nothing would be the most expensive thing this worker does.
   */
  async scheduled(event: ScheduledController, env: Env): Promise<void> {
    if (event.cron === '17 3 * * *') {
      await sweep(
        env.MEDIA,
        env.DB,
        Number(env.MEDIA_RETENTION_DAYS) || 7,
        systemClock.now(),
      );
      return;
    }

    await runJobsTick({
      db: env.DB,
      publisher: publisherFor(env),
      clock: systemClock,
      mediaPublicBase: env.MEDIA_PUBLIC_BASE,
    });
    await runTokenRefresh(env.DB, oauthConfig(env), systemClock);
  },
};

// ------------------------------------------------------------------ handlers

async function handleUpload(request: Request, env: Env, now: Date): Promise<Response> {
  const form = await request.formData();
  const file = form.get('file');
  if (file === null || typeof file === 'string') {
    return oops('Send the media as a `file` part.', 400);
  }
  if (file.size > MAX_UPLOAD_BYTES) {
    return oops(
      `That file is ${(file.size / 1048576).toFixed(1)}MB. Instagram will not ` +
        'accept an image over 8MB.',
      413,
    );
  }

  const result = await upload(
    env.MEDIA,
    env.DB,
    {
      name: file.name,
      contentType: file.type || 'application/octet-stream',
      body: await file.arrayBuffer(),
    },
    env.MEDIA_PUBLIC_BASE,
    now,
  );
  return json(result);
}

async function handleEnqueue(request: Request, env: Env, now: Date): Promise<Response> {
  const body = (await request.json()) as Record<string, unknown>;
  const targetId = Number(body['target_id']);
  const channelId = String(body['channel_id'] ?? '');
  const idempotencyKey = String(body['idempotency_key'] ?? '');
  const scheduledFor = String(body['scheduled_for'] ?? '');

  if (!Number.isInteger(targetId) || channelId === '' || idempotencyKey === '') {
    return oops('A job needs a target_id, a channel_id and an idempotency_key.', 400);
  }

  // The desktop's key, enforced by a UNIQUE index. A retried enqueue — the
  // desktop lost the reply and sent it again — finds the job already here and
  // returns it, rather than queuing a second copy of the same post.
  const existing = await env.DB.prepare(
    'SELECT id, state FROM jobs WHERE idempotency_key = ?',
  )
    .bind(idempotencyKey)
    .first<{ id: string; state: string }>();
  if (existing !== null) {
    return json({ job_id: existing.id, state: existing.state, duplicate: true });
  }

  const id = crypto.randomUUID();
  await env.DB.prepare(
    `INSERT INTO jobs (id, target_id, channel_id, caption, media_ids,
                       scheduled_for, state, created_at, idempotency_key)
     VALUES (?, ?, ?, ?, ?, ?, 'queued', ?, ?)`,
  )
    .bind(
      id,
      targetId,
      channelId,
      String(body['caption'] ?? ''),
      Array.isArray(body['media_ids']) ? body['media_ids'].join(',') : '',
      scheduledFor || iso(now),
      iso(now),
      idempotencyKey,
    )
    .run();

  return json({ job_id: id, state: 'queued', duplicate: false });
}

/**
 * Cancel, but only while cancelling still means anything.
 *
 * A job that has been claimed may already be at Meta, and telling an operator
 * it was cancelled when it is about to appear on their Page would be worse
 * than refusing.
 */
async function handleCancel(env: Env, jobId: string, now: Date): Promise<Response> {
  const result = await env.DB.prepare(
    `UPDATE jobs SET state = 'cancelled', finished_at = ?
      WHERE id = ? AND state = 'queued' AND lease_until IS NULL`,
  )
    .bind(iso(now), jobId)
    .run();

  if (result.meta.changes === 1) return json({ cancelled: true });

  const job = await env.DB.prepare('SELECT state FROM jobs WHERE id = ?')
    .bind(jobId)
    .first<{ state: string }>();
  if (job === null) return oops('No such job.', 404);
  return json(
    {
      cancelled: false,
      state: job.state,
      message:
        'This has already been picked up and may already be at the platform. ' +
        'Check the account before assuming it did not go out.',
    },
    409,
  );
}

async function handleCallback(
  env: Env,
  url: URL,
  which: 'instagram' | 'facebook',
  now: Date,
): Promise<Response> {
  const code = url.searchParams.get('code');
  if (code === null) {
    const denied = url.searchParams.get('error_description') ?? 'No code came back.';
    return new Response(`Could not connect: ${denied}`, { status: 400 });
  }

  const config = oauthConfig(env);
  const result =
    which === 'instagram'
      ? await completeInstagramLogin(config, code, now)
      : await completeFacebookLogin(config, code, now);

  if (!result.ok) {
    return new Response(`Could not connect: ${result.message}`, { status: 502 });
  }

  const accounts: ConnectedAccount[] = Array.isArray(result.value)
    ? result.value
    : [result.value];

  for (const account of accounts) {
    await env.DB.prepare(
      `INSERT INTO channels (id, platform, auth_path, external_id, handle,
                             display_name, access_token, parent_token,
                             issued_at, expires_at, state, last_error)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'connected', '')
       ON CONFLICT(platform, external_id) DO UPDATE SET
         access_token = excluded.access_token,
         parent_token = excluded.parent_token,
         handle = excluded.handle,
         display_name = excluded.display_name,
         issued_at = excluded.issued_at,
         expires_at = excluded.expires_at,
         last_refreshed = NULL,
         state = 'connected',
         last_error = ''`,
    )
      .bind(
        crypto.randomUUID(),
        account.platform,
        account.authPath,
        account.externalId,
        account.handle,
        account.displayName,
        account.accessToken,
        account.parentToken,
        iso(now),
        account.expiresAt === null ? null : iso(account.expiresAt),
      )
      .run();
  }

  const names = accounts.map((a) => a.handle || a.externalId).join(', ');
  return new Response(
    `Connected ${names}. You can close this tab and go back to Social Manager.`,
    { headers: { 'content-type': 'text/plain' } },
  );
}
