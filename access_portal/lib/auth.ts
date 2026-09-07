import crypto from "crypto";
import type { NextRequest } from "next/server";

import { assertDbName } from "./db.ts";

/**
 * Portal authentication. Two shapes of the same signed token:
 *
 *   - the **bearer token** the products' control apps hold after
 *     `POST /api/control/login`
 *   - the **session cookie** a person holds after signing in at
 *     portal.theye.7void.uk
 *
 * Both are HMAC-SHA256 over a base64url payload — no server-side session store
 * and no external JWT dependency. The payload carries `db`, the company's own
 * database, so every `/api/control/*` read is pinned to the tenant that signed
 * in and can never be pointed at another company's data by the caller.
 */

const DEFAULT_TTL = 12 * 60 * 60; // 12 hours
const WEB_TTL = 7 * 24 * 60 * 60; // 7 days for the browser session

export const SESSION_COOKIE = "theye_session";

/** Fail loudly in production rather than signing with a guessable secret. */
function secret(): string {
  const s = process.env.PORTAL_SECRET;
  if (s && s.length > 0) return s;
  if (process.env.NODE_ENV === "production") {
    throw new Error("PORTAL_SECRET is not configured");
  }
  return "dev-insecure-secret-change-in-production";
}

export interface Claims {
  sub: string; // account username
  aid: number; // account id
  cid: number; // company id
  company: string; // company display name
  /// The company's URL slug, which is also its subdomain. Compared against the
  /// Host header so a token only works at its own company's address.
  slug: string;
  db: string; // the company's own database
  role: string;
  /**
   * Which of the thirteen products this company runs.
   *
   * Optional because tokens minted before this field existed are still valid
   * and must keep working until they expire. A caller that needs it treats
   * absent as unknown and reads `companies.product` instead.
   *
   * It exists so a product web can refuse an account belonging to a different
   * product. Without it, signing in to the pharmacy's web with a school's
   * account renders every page empty, which reads as broken rather than as
   * wrong door.
   */
  product?: string;
  iat: number;
  exp: number;
}

export type TokenInput = Omit<Claims, "iat" | "exp">;

export function signToken(data: TokenInput, ttlSeconds = DEFAULT_TTL): string {
  const now = Math.floor(Date.now() / 1000);
  const payload: Claims = { ...data, iat: now, exp: now + ttlSeconds };
  const body = Buffer.from(JSON.stringify(payload)).toString("base64url");
  const sig = crypto
    .createHmac("sha256", secret())
    .update(body)
    .digest("base64url");
  return `${body}.${sig}`;
}

/** Sign a longer-lived token for the browser session cookie. */
export function signWebSession(data: TokenInput): string {
  return signToken(data, WEB_TTL);
}

export function verifyToken(token: string | null | undefined): Claims | null {
  if (!token) return null;
  const [body, sig] = token.split(".");
  if (!body || !sig) return null;
  const expected = crypto
    .createHmac("sha256", secret())
    .update(body)
    .digest("base64url");
  const a = Buffer.from(sig);
  const b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  try {
    const claims = JSON.parse(
      Buffer.from(body, "base64url").toString(),
    ) as Claims;
    if (claims.exp && claims.exp < Math.floor(Date.now() / 1000)) return null;
    // A tampered payload cannot reach here, but a token minted before a schema
    // change could lack `db`; treat that as unauthenticated rather than
    // letting an undefined database name flow into a connection string.
    if (!claims.db) return null;
    assertDbName(claims.db);
    return claims;
  } catch {
    return null;
  }
}

/** Pull the bearer token out of the Authorization header. */
export function bearer(req: NextRequest): string {
  const h = req.headers.get("authorization") || "";
  return h.startsWith("Bearer ") ? h.slice(7).trim() : "";
}

/**
 * The signed-in caller, from either the bearer header (control apps) or the
 * session cookie (browser).
 */
/**
 * The desktop's `Session.isManager`, as the portal sees it.
 *
 * Defined here because roles live here, and because it had been written out
 * three times -- lib/commands.ts, the security-question route, and nearly a
 * fourth. Three copies of a permission check is three chances for one of them
 * to disagree about who counts as a manager.
 */
export function isManager(role: string): boolean {
  return role === "manager" || role === "owner" || role === "admin";
}

export function currentClaims(req: NextRequest): Claims | null {
  return (
    verifyToken(bearer(req)) ||
    verifyToken(req.cookies.get(SESSION_COOKIE)?.value)
  );
}

// ---------------------------------------------------------------------------
// Passwords
// ---------------------------------------------------------------------------

const SCRYPT_N = 16384; // ~16 MB of work per hash; fine for a serverless route
const KEY_LEN = 64;

/**
 * `scrypt$N$salt$hash`. Node's built-in scrypt keeps the dependency list at
 * zero while still being a memory-hard KDF — the products' local SQLite stores
 * `password_plain` so a manager can read staff credentials back, but a portal
 * login is internet-facing and must never be reversible.
 */
export function hashPassword(password: string): string {
  const salt = crypto.randomBytes(16);
  const key = crypto.scryptSync(password, salt, KEY_LEN, { N: SCRYPT_N });
  return `scrypt$${SCRYPT_N}$${salt.toString("base64url")}$${key.toString(
    "base64url",
  )}`;
}

export function verifyPassword(password: string, stored: string): boolean {
  const parts = stored.split("$");
  if (parts.length !== 4 || parts[0] !== "scrypt") return false;
  const N = Number(parts[1]);
  if (!Number.isInteger(N) || N < 1024) return false;
  try {
    const salt = Buffer.from(parts[2], "base64url");
    const expected = Buffer.from(parts[3], "base64url");
    const key = crypto.scryptSync(password, salt, expected.length, { N });
    return (
      key.length === expected.length && crypto.timingSafeEqual(key, expected)
    );
  } catch {
    return false;
  }
}

// ---------------------------------------------------------------------------
// License keys
// ---------------------------------------------------------------------------

// Crockford-style alphabet: no I, L, O, U, so a key read off an invoice or
// dictated over the phone cannot be mistyped into a different valid key.
const KEY_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/** `THEYE-XXXXX-XXXXX-XXXXX`, generated from a CSPRNG. */
export function generateLicenseKey(): string {
  const group = () =>
    Array.from(
      crypto.randomBytes(5),
      (b) => KEY_ALPHABET[b % KEY_ALPHABET.length],
    ).join("");
  return `THEYE-${group()}-${group()}-${group()}`;
}

/** Accept keys typed in any case or with stray spaces. */
export function normalizeLicenseKey(key: string): string {
  return key.trim().toUpperCase().replace(/\s+/g, "");
}

/** Constant-time compare for the admin shared secret. */
export function adminAuthorized(req: NextRequest): boolean {
  const expected = process.env.ADMIN_SECRET;
  if (!expected) return false;
  const got = bearer(req) || req.headers.get("x-admin-secret") || "";
  const a = Buffer.from(got);
  const b = Buffer.from(expected);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}
