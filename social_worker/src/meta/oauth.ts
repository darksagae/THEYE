import type { ChannelRow, MetaResult } from '../types.js';
import { asString, call, field } from './http.js';

/**
 * Connecting an account, and keeping it connected.
 *
 * Two paths, because Meta has two and they are not interchangeable:
 *
 *  * **Instagram Login** (`instagram_business_basic`,
 *    `instagram_business_content_publish`) authorises straight through
 *    Instagram and **needs no Facebook Page**. This is the default here, and
 *    the reason is in `build/RESEARCH/social-platforms.md`: Facebook was
 *    blocked in Uganda from January 2021 to June 2026, so a Ugandan client's
 *    Page has had no audience for five and a half years. Requiring one in
 *    order to post to Instagram would be solving a problem this market does
 *    not have.
 *  * **Facebook Login** (`pages_manage_posts`, `pages_read_engagement`) is for
 *    publishing to a Page, which is the only thing Facebook permits at all —
 *    personal profiles have not been publishable for years and never will be.
 *
 * Neither needs App Review while the operator's app is in Development mode and
 * the operator holds a role on it — which, since it is their own app, they do.
 * That is what lets this ship without waiting on a review queue. Meta's stated
 * policy is that production apps should be in Live mode; the README says so
 * rather than pretending Development mode is the intended destination.
 */

export interface OAuthConfig {
  host: string;
  instagramHost: string;
  instagramAuthHost: string;
  version: string;
  metaAppId: string;
  metaAppSecret: string;
  instagramAppId: string;
  instagramAppSecret: string;
  /** This worker's own public URL. The redirect must match Meta's allow-list. */
  publicBaseUrl: string;
}

export const INSTAGRAM_SCOPES = [
  'instagram_business_basic',
  'instagram_business_content_publish',
].join(',');

export const FACEBOOK_SCOPES = [
  'pages_show_list',
  'pages_manage_posts',
  'pages_read_engagement',
].join(',');

export function instagramAuthorizeUrl(c: OAuthConfig, state: string): string {
  const query = new URLSearchParams({
    client_id: c.instagramAppId,
    redirect_uri: `${c.publicBaseUrl}/oauth/instagram/callback`,
    response_type: 'code',
    scope: INSTAGRAM_SCOPES,
    state,
  });
  return `https://www.instagram.com/oauth/authorize?${query}`;
}

export function facebookAuthorizeUrl(c: OAuthConfig, state: string): string {
  const query = new URLSearchParams({
    client_id: c.metaAppId,
    redirect_uri: `${c.publicBaseUrl}/oauth/facebook/callback`,
    response_type: 'code',
    scope: FACEBOOK_SCOPES,
    state,
  });
  return `https://www.facebook.com/${c.version}/dialog/oauth?${query}`;
}

export interface ConnectedAccount {
  platform: 'facebook' | 'instagram';
  authPath: 'instagram_login' | 'facebook_login';
  externalId: string;
  handle: string;
  displayName: string;
  accessToken: string;
  parentToken: string;
  /** Null when the credential does not expire on its own — a Page token. */
  expiresAt: Date | null;
}

/**
 * Instagram Login, end to end: code → 1-hour token → 60-day token → account.
 *
 * Three hosts in three steps, which is not a mistake in the code: the exchange
 * happens on `api.instagram.com` and everything after it on
 * `graph.instagram.com`.
 */
export async function completeInstagramLogin(
  c: OAuthConfig,
  code: string,
  now: Date,
): Promise<MetaResult<ConnectedAccount>> {
  const form = new URLSearchParams({
    client_id: c.instagramAppId,
    client_secret: c.instagramAppSecret,
    grant_type: 'authorization_code',
    redirect_uri: `${c.publicBaseUrl}/oauth/instagram/callback`,
    code,
  });
  const short = await call(
    `${c.instagramAuthHost}/oauth/access_token`,
    { method: 'POST', body: form },
    (body) => {
      const token = asString(field(body, 'access_token'));
      const userId = field(body, 'user_id');
      if (token === null || userId === undefined) return null;
      return { token, userId: String(userId) };
    },
  );
  if (!short.ok) return short;

  // The short-lived token lasts an hour, which is no use to a scheduler.
  const longQuery = new URLSearchParams({
    grant_type: 'ig_exchange_token',
    client_secret: c.instagramAppSecret,
    access_token: short.value.token,
  });
  const long = await call(
    `${c.instagramHost}/access_token?${longQuery}`,
    { method: 'GET' },
    parseLongLived,
  );
  if (!long.ok) return long;

  const profile = await call(
    `${c.instagramHost}/${c.version}/me?${new URLSearchParams({
      fields: 'user_id,username,name',
      access_token: long.value.token,
    })}`,
    { method: 'GET' },
    (body) => ({
      id: asString(field(body, 'user_id')) ?? short.value.userId,
      username: asString(field(body, 'username')) ?? '',
      name: asString(field(body, 'name')) ?? '',
    }),
  );
  if (!profile.ok) return profile;

  return {
    ok: true,
    value: {
      platform: 'instagram',
      authPath: 'instagram_login',
      externalId: profile.value.id,
      handle: profile.value.username,
      displayName: profile.value.name,
      accessToken: long.value.token,
      parentToken: '',
      expiresAt: new Date(now.getTime() + long.value.expiresIn * 1000),
    },
  };
}

/**
 * Facebook Login: code → user token → long-lived user token → Page token.
 *
 * The Page token that comes back reports `expires_at: 0` and does not expire.
 * The long-lived **user** token behind it does, in about 60 days, and when it
 * dies the Page token stops working with no warning of its own — which is why
 * it is kept as `parent_token` and refreshed rather than thrown away.
 */
export async function completeFacebookLogin(
  c: OAuthConfig,
  code: string,
  now: Date,
): Promise<MetaResult<ConnectedAccount[]>> {
  const base = `${c.host}/${c.version}`;

  const short = await call(
    `${base}/oauth/access_token?${new URLSearchParams({
      client_id: c.metaAppId,
      client_secret: c.metaAppSecret,
      redirect_uri: `${c.publicBaseUrl}/oauth/facebook/callback`,
      code,
    })}`,
    { method: 'GET' },
    (body) => {
      const token = asString(field(body, 'access_token'));
      return token === null ? null : { token };
    },
  );
  if (!short.ok) return short;

  const long = await call(
    `${base}/oauth/access_token?${new URLSearchParams({
      grant_type: 'fb_exchange_token',
      client_id: c.metaAppId,
      client_secret: c.metaAppSecret,
      fb_exchange_token: short.value.token,
    })}`,
    { method: 'GET' },
    parseLongLived,
  );
  if (!long.ok) return long;

  const userToken = long.value.token;
  const pages = await call(
    `${base}/me/accounts?${new URLSearchParams({
      fields: 'id,name,username,access_token',
      access_token: userToken,
    })}`,
    { method: 'GET' },
    (body) => {
      const data = field(body, 'data');
      return Array.isArray(data) ? { data } : null;
    },
  );
  if (!pages.ok) return pages;

  const accounts: ConnectedAccount[] = [];
  for (const page of pages.value.data) {
    const id = asString(field(page, 'id'));
    const token = asString(field(page, 'access_token'));
    if (id === null || token === null) continue;
    accounts.push({
      platform: 'facebook',
      authPath: 'facebook_login',
      externalId: id,
      handle: asString(field(page, 'username')) ?? id,
      displayName: asString(field(page, 'name')) ?? '',
      accessToken: token,
      parentToken: userToken,
      // The Page token itself does not expire. What is recorded here is when
      // the user token behind it does, because that is what actually kills it.
      expiresAt: new Date(now.getTime() + long.value.expiresIn * 1000),
    });
  }
  return { ok: true, value: accounts };
}

function parseLongLived(body: unknown): { token: string; expiresIn: number } | null {
  const token = asString(field(body, 'access_token'));
  if (token === null) return null;
  const raw = field(body, 'expires_in');
  // 60 days is what both long-lived exchanges return today. Falling back to it
  // rather than to zero matters: a missing field must not make a healthy token
  // look expired and get thrown away.
  const expiresIn = typeof raw === 'number' && raw > 0 ? raw : 60 * 24 * 3600;
  return { token, expiresIn };
}

// ---------------------------------------------------------------- refreshing

/**
 * Refresh **early**, at day 50 of 60.
 *
 * An Instagram long-lived token can only be refreshed while it is still alive.
 * Once it expires there is no path back but a human signing in again. Waiting
 * until day 59 means a Cloudflare incident, a suspended account or a
 * fortnight's holiday turns a refreshable token into a dead one.
 *
 * Ten days of margin costs nothing — a refresh returns a fresh 60 days from
 * the moment it happens, so refreshing early does not shorten anything.
 */
export const REFRESH_WHEN_REMAINING_UNDER_DAYS = 10;

/**
 * Meta refuses to refresh a token less than 24 hours old.
 *
 * Without this check a worker that has just connected an account would try to
 * refresh it on the very next tick, fail, and log that failure every minute
 * for a day.
 */
export const MIN_TOKEN_AGE_HOURS = 24;

export type RefreshVerdict =
  | { action: 'refresh' }
  | { action: 'skip'; reason: string }
  | { action: 'mark-dead'; reason: string };

/** Whether a channel's credential should be refreshed on this tick. */
export function refreshVerdict(channel: ChannelRow, now: Date): RefreshVerdict {
  if (channel.expires_at === null) {
    return { action: 'skip', reason: 'This credential does not expire on its own.' };
  }
  const expires = new Date(channel.expires_at);
  if (expires <= now) {
    return {
      action: 'mark-dead',
      reason:
        'This token expired. Meta cannot refresh an expired token, so the ' +
        'account has to be connected again by hand.',
    };
  }

  const issued = new Date(channel.last_refreshed ?? channel.issued_at);
  const ageHours = (now.getTime() - issued.getTime()) / 3_600_000;
  if (ageHours < MIN_TOKEN_AGE_HOURS) {
    return {
      action: 'skip',
      reason: 'Meta will not refresh a token less than 24 hours old.',
    };
  }

  const remainingDays = (expires.getTime() - now.getTime()) / 86_400_000;
  if (remainingDays > REFRESH_WHEN_REMAINING_UNDER_DAYS) {
    return { action: 'skip', reason: 'Not due yet.' };
  }
  return { action: 'refresh' };
}

export async function refreshInstagram(
  c: OAuthConfig,
  channel: ChannelRow,
): Promise<MetaResult<{ token: string; expiresIn: number }>> {
  return call(
    `${c.instagramHost}/refresh_access_token?${new URLSearchParams({
      grant_type: 'ig_refresh_token',
      access_token: channel.access_token,
    })}`,
    { method: 'GET' },
    parseLongLived,
  );
}

export async function refreshFacebook(
  c: OAuthConfig,
  channel: ChannelRow,
): Promise<MetaResult<{ token: string; expiresIn: number }>> {
  // The Page token is not what is refreshed — the long-lived user token behind
  // it is, and a fresh Page token is then re-derived from that.
  return call(
    `${c.host}/${c.version}/oauth/access_token?${new URLSearchParams({
      grant_type: 'fb_exchange_token',
      client_id: c.metaAppId,
      client_secret: c.metaAppSecret,
      fb_exchange_token: channel.parent_token || channel.access_token,
    })}`,
    { method: 'GET' },
    parseLongLived,
  );
}

/**
 * Get a fresh Page token from a fresh user token.
 *
 * Needed because refreshing Facebook does **not** hand back a Page token — it
 * hands back a long-lived *user* token, and the Page token has to be re-derived
 * from it. Writing the user token into a Page channel's `access_token` would
 * produce a credential that looks healthy and cannot post to the Page.
 */
export async function rederivePageToken(
  c: OAuthConfig,
  userToken: string,
  pageId: string,
): Promise<MetaResult<{ token: string }>> {
  return call(
    `${c.host}/${c.version}/${pageId}?${new URLSearchParams({
      fields: 'access_token',
      access_token: userToken,
    })}`,
    { method: 'GET' },
    (body) => {
      const token = asString(field(body, 'access_token'));
      return token === null ? null : { token };
    },
  );
}
