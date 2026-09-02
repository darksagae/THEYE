/**
 * The product web's own sign-in cookie.
 *
 * It holds one thing: the portal token. First-party on the product's own
 * domain, so `SameSite=Lax` is enough and the browser never makes a cross-site
 * request at all — which is the whole reason the back-end-for-frontend shape
 * was chosen over letting the page call the portal directly.
 *
 * `httpOnly` is not a detail here. The token is a bearer credential for the
 * company's entire database; script on the page must not be able to read it,
 * and nothing on the page needs to.
 */

import type { PortalSession } from "./portal.ts";

export const WEB_SESSION_COOKIE = "theye_web";

export interface CookieOptions {
  name: string;
  value: string;
  httpOnly: boolean;
  secure: boolean;
  sameSite: "lax";
  path: string;
  maxAge: number;
}

/** Seven days, matching the portal's own cookie so the two expire together. */
const MAX_AGE = 7 * 24 * 60 * 60;

export function webSessionCookie(value: string): CookieOptions {
  return {
    name: WEB_SESSION_COOKIE,
    value,
    httpOnly: true,
    secure: process.env.NODE_ENV === "production",
    sameSite: "lax",
    path: "/",
    maxAge: MAX_AGE,
  };
}

export function clearedWebSessionCookie(): CookieOptions {
  return { ...webSessionCookie(""), maxAge: 0 };
}

/**
 * What the token says about who is signed in — **without verifying it**.
 *
 * That is deliberate and it is safe, because none of this is a permission.
 * The product web has no secret to verify with and should not have one: the
 * portal is the authority, and every read is refused there if the signature
 * is wrong. What comes back from here only ever decides what a page *says* —
 * whose name is in the corner, which company, which sidebar to draw — and a
 * forged token buys somebody a sidebar and no data.
 *
 * The one rule that follows: never gate a write or a read on this. Ask the
 * portal, which checks.
 */
export interface WebClaims {
  username: string;
  company: string;
  slug: string;
  role: string;
  product?: string;
  expiresAt: number;
}

export function readClaims(token: string | undefined | null): WebClaims | null {
  if (!token) return null;
  const body = token.split(".")[0];
  if (!body) return null;
  try {
    const raw = JSON.parse(
      Buffer.from(body, "base64url").toString("utf8"),
    ) as Record<string, unknown>;
    if (typeof raw.sub !== "string" || typeof raw.slug !== "string") return null;
    return {
      username: raw.sub,
      company: String(raw.company ?? ""),
      slug: raw.slug,
      role: String(raw.role ?? ""),
      product: typeof raw.product === "string" ? raw.product : undefined,
      expiresAt: Number(raw.exp ?? 0),
    };
  } catch {
    // A cookie from an older shape, or a truncated one. Signed out is the
    // correct reading of a cookie we cannot make sense of.
    return null;
  }
}

/**
 * The session a page has, or null.
 *
 * An expired token is treated as no session rather than passed on to fail at
 * the portal: the person is shown the sign-in form, which is what they need,
 * instead of an error about a session they cannot see.
 */
export function sessionFrom(
  token: string | undefined | null,
): (PortalSession & { claims: WebClaims }) | null {
  const claims = readClaims(token);
  if (!claims || !token) return null;
  if (claims.expiresAt && claims.expiresAt * 1000 <= Date.now()) return null;
  return { token, slug: claims.slug, claims };
}

/**
 * Whether this token belongs to the product this web serves.
 *
 * A school's account signing in at the pharmacy's web would otherwise reach
 * its own company's database through a pharmacy's screens and find every page
 * empty — which reads as broken software rather than as the wrong door.
 *
 * A token minted before `product` existed has none, and is let through: it is
 * a real sign-in that predates the check, and refusing it would lock people
 * out for the length of a token's life over a label.
 */
export function belongsToProduct(
  claims: WebClaims,
  product: string,
): boolean {
  return claims.product === undefined || claims.product === product;
}
