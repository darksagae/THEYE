import type { MetaResult } from '../types.js';
import { refused, unknown } from '../types.js';

/**
 * One place where an HTTP call becomes a [MetaResult], and therefore the one
 * place that decides whether a failure may be retried.
 *
 * The classification, and why each way round:
 *
 *  * **4xx → `refused`.** Meta read the request and rejected it. Nothing was
 *    published. A 429 lands here too: a rate limit is a refusal, not a
 *    mystery.
 *  * **5xx → `unknown`.** Meta's own error. It may have done the work before
 *    falling over.
 *  * **Network error or timeout → `unknown`.** The request may have arrived.
 *  * **2xx with a body that will not parse → `unknown`.** This one looks like
 *    paranoia and is not: a 200 means it almost certainly *did* publish, and
 *    treating an unreadable success as a failure to retry would post twice.
 *
 * Everything downstream depends on this being right, so it is deliberately the
 * only classifier in the worker.
 */
export async function call<T>(
  url: string,
  init: RequestInit,
  parse: (body: unknown) => T | null,
  timeoutMs = 15_000,
): Promise<MetaResult<T>> {
  let response: Response;
  try {
    response = await fetch(url, { ...init, signal: AbortSignal.timeout(timeoutMs) });
  } catch (error) {
    return unknown(describe(error));
  }

  let body: unknown = null;
  let raw = '';
  try {
    raw = await response.text();
    body = raw.length > 0 ? JSON.parse(raw) : {};
  } catch {
    body = null;
  }

  if (!response.ok) {
    const message = metaError(body) ?? `${response.status} ${truncate(raw)}`;
    return response.status >= 500
      ? unknown(`Meta returned ${response.status}. ${message}`)
      : refused(message);
  }

  if (body === null) {
    return unknown(
      'Meta accepted the request but the reply could not be read, so whether ' +
        'it published is not known.',
    );
  }

  const parsed = parse(body);
  if (parsed === null) {
    return unknown(
      'Meta accepted the request but the reply did not contain what was ' +
        'expected, so whether it published is not known.',
    );
  }
  return { ok: true, value: parsed };
}

/** Meta's error envelope, which is more useful than the status line. */
function metaError(body: unknown): string | null {
  if (typeof body !== 'object' || body === null) return null;
  const error = (body as { error?: unknown }).error;
  if (typeof error !== 'object' || error === null) return null;
  const e = error as { message?: unknown; code?: unknown; error_user_msg?: unknown };
  // error_user_msg is the one written for a person to read, when it is there.
  const message =
    typeof e.error_user_msg === 'string' && e.error_user_msg.length > 0
      ? e.error_user_msg
      : typeof e.message === 'string'
        ? e.message
        : null;
  if (message === null) return null;
  return typeof e.code === 'number' ? `${message} (code ${e.code})` : message;
}

function describe(error: unknown): string {
  if (error instanceof Error) {
    if (error.name === 'TimeoutError') {
      return 'The request to Meta timed out with no reply.';
    }
    return `The request to Meta failed: ${error.message}`;
  }
  return 'The request to Meta failed.';
}

const truncate = (s: string, n = 200): string =>
  s.length <= n ? s : `${s.slice(0, n)}…`;

export const asString = (v: unknown): string | null =>
  typeof v === 'string' && v.length > 0 ? v : null;

export const field = (body: unknown, name: string): unknown =>
  typeof body === 'object' && body !== null
    ? (body as Record<string, unknown>)[name]
    : undefined;
