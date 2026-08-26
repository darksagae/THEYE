/**
 * Who may talk to this worker.
 *
 * One shared install token, checked in constant time. Phase 2 is one install
 * per worker — the operator deploys their own — so there is one credential and
 * no user model to get wrong.
 *
 * The token guards `/v1/*` only. The OAuth routes are reached from a browser
 * that has no way to carry it, and are protected instead by the `state`
 * parameter and by Meta refusing to redirect anywhere but the registered URL.
 */
export function authorised(request: Request, installToken: string): boolean {
  const header = request.headers.get('authorization') ?? '';
  const prefix = 'Bearer ';
  if (!header.startsWith(prefix)) return false;
  return timingSafeEqual(header.slice(prefix.length), installToken);
}

/**
 * Compare without leaking the answer through how long it took.
 *
 * A plain `===` returns as soon as two bytes differ, so an attacker who can
 * time the response can recover the token one character at a time. It is a
 * real attack on a public HTTPS endpoint, and the fix is four lines.
 */
export function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}
