/**
 * The sign-in half of a product web, as handlers each product mounts.
 *
 * Thirteen webs, one copy of the login code — the same arrangement the desktop
 * has, where thirteen Flutter products share `theye_pos`. A product's
 * `app/api/auth/login/route.ts` is one line:
 *
 * ```ts
 * export const POST = loginRoute({ product: "pharma_pos" });
 * ```
 *
 * None of these handlers touch a database. They forward to `access_portal`,
 * take the token it hands back, and put it in this web's own cookie.
 */

import { NextRequest, NextResponse } from "next/server";

import { portalOrigin, PortalError } from "./portal.ts";
import {
  WEB_SESSION_COOKIE,
  belongsToProduct,
  clearedWebSessionCookie,
  readClaims,
  sessionFrom,
  webSessionCookie,
} from "./session.ts";

export interface RouteConfig {
  /** The product directory name, e.g. "pharma_pos". */
  product: string;
}

/** Read this request's session, or null. Every page and route starts here. */
export function currentSession(req: NextRequest) {
  return sessionFrom(req.cookies.get(WEB_SESSION_COOKIE)?.value);
}

async function portalPost(
  path: string,
  body: unknown,
  slug: string | null = null,
): Promise<{ status: number; body: Record<string, unknown> }> {
  const res = await fetch(`${portalOrigin(slug)}${path}`, {
    method: "POST",
    cache: "no-store",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
  let parsed: Record<string, unknown> = {};
  try {
    parsed = (await res.json()) as Record<string, unknown>;
  } catch {
    // A gateway page rather than JSON.
  }
  return { status: res.status, body: parsed };
}

/**
 * POST /api/auth/login  { identifier, password }
 *
 * Signs in against `/api/control/login`, which is the portal's endpoint for
 * bearer clients and hands the token back in the body — unlike
 * `/api/auth/login`, which sets a cookie on the *portal's* domain that this
 * web could never read.
 */
export function loginRoute(config: RouteConfig) {
  return async function POST(req: NextRequest) {
    let body: Record<string, unknown>;
    try {
      body = (await req.json()) as Record<string, unknown>;
    } catch {
      return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
    }

    const identifier = String(body.identifier ?? body.username ?? "").trim();
    const password = String(body.password ?? "");
    if (!identifier || !password) {
      return NextResponse.json(
        { error: "Enter your username and password." },
        { status: 400 },
      );
    }

    let answer;
    try {
      answer = await portalPost("/api/control/login", { identifier, password });
    } catch {
      // The portal is unreachable. Saying so is better than "incorrect
      // password", which sends somebody hunting for a password that is fine.
      return NextResponse.json(
        { error: "Could not reach the portal. Check your connection." },
        { status: 502 },
      );
    }

    if (answer.status !== 200 || typeof answer.body.token !== "string") {
      return NextResponse.json(
        { error: String(answer.body.error ?? "Incorrect username or password.") },
        { status: answer.status === 200 ? 502 : answer.status },
      );
    }

    const token = answer.body.token;
    const claims = readClaims(token);
    if (!claims) {
      return NextResponse.json(
        { error: "The portal returned a sign-in this site cannot read." },
        { status: 502 },
      );
    }

    if (!belongsToProduct(claims, config.product)) {
      // The wrong door, said plainly. Letting it through would show this
      // person their own company's records through the wrong product's
      // screens, and every page would be empty for a reason nothing explains.
      return NextResponse.json(
        {
          error:
            "That account belongs to a different THEYE product. Check the " +
            "address you are signing in at.",
        },
        { status: 403 },
      );
    }

    const res = NextResponse.json({
      ok: true,
      company: claims.company,
      username: claims.username,
      role: claims.role,
    });
    res.cookies.set(webSessionCookie(token));
    return res;
  };
}

/** POST /api/auth/logout — clears this web's cookie and nothing else. */
export function logoutRoute() {
  return async function POST() {
    const res = NextResponse.json({ ok: true });
    res.cookies.set(clearedWebSessionCookie());
    return res;
  };
}

/** GET /api/auth/me — who the page should say is signed in. */
export function meRoute() {
  return async function GET(req: NextRequest) {
    const session = currentSession(req);
    if (!session) {
      return NextResponse.json({ signedIn: false }, { status: 401 });
    }
    return NextResponse.json({
      signedIn: true,
      username: session.claims.username,
      company: session.claims.company,
      role: session.claims.role,
    });
  };
}

/**
 * POST /api/auth/recover — getting back in when both halves are gone.
 *
 * Two steps against the portal's `/api/auth/recover`: `{ identifier }` asks
 * for the question, `{ identifier, answer, newPassword }` answers it. The
 * username comes back on success, because it is the half they came for.
 *
 * Nothing here interprets the portal's refusals — they are deliberately
 * indistinguishable ("no such account", "no question set", "not active" all
 * read the same) so this endpoint cannot be used to ask which email addresses
 * have accounts, and re-wording them here would undo that.
 */
export function recoverRoute() {
  return async function POST(req: NextRequest) {
    let body: Record<string, unknown>;
    try {
      body = (await req.json()) as Record<string, unknown>;
    } catch {
      return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
    }

    try {
      const answer = await portalPost("/api/auth/recover", body);
      return NextResponse.json(answer.body, { status: answer.status });
    } catch {
      return NextResponse.json(
        { error: "Could not reach the portal. Check your connection." },
        { status: 502 },
      );
    }
  };
}

/**
 * One authenticated call to the portal's bare apex, bearer-forwarded.
 *
 * Bare apex rather than the company's own subdomain — same reasoning as
 * `loginRoute`: the caller already has a session, so the bearer token
 * carries the company, and nothing here needs the wildcard subdomain that
 * `portalFetch` in `portal.ts` relies on for tenant-scoped record reads.
 */
async function portalAuthed(
  method: "GET" | "POST",
  path: string,
  token: string,
  body?: unknown,
): Promise<{ status: number; body: Record<string, unknown> }> {
  const res = await fetch(`${portalOrigin(null)}${path}`, {
    method,
    cache: "no-store",
    headers: {
      authorization: `Bearer ${token}`,
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
    },
    ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
  });
  let parsed: Record<string, unknown> = {};
  try {
    parsed = (await res.json()) as Record<string, unknown>;
  } catch {
    // A gateway page rather than JSON.
  }
  return { status: res.status, body: parsed };
}

/**
 * GET/POST /api/auth/security-question — setting and checking the question
 * that gets you back in.
 *
 * The portal's own `/api/auth/security-question` existed and worked, and was
 * reachable from nowhere: `RecoverySetup`'s form and its "is one already
 * set?" check both call a path on *this* web, same-origin, and until now
 * nothing here answered it — every attempt to set a question 404'd, silently,
 * on every product. `recoverRoute` above is the asking half; this is the
 * setting half.
 */
export function securityQuestionRoute() {
  return {
    async GET(req: NextRequest) {
      const session = currentSession(req);
      if (!session) {
        return NextResponse.json({ error: "Sign in first" }, { status: 401 });
      }
      const answer = await portalAuthed(
        "GET",
        "/api/auth/security-question",
        session.token,
      );
      return NextResponse.json(answer.body, { status: answer.status });
    },
    async POST(req: NextRequest) {
      const session = currentSession(req);
      if (!session) {
        return NextResponse.json({ error: "Sign in first" }, { status: 401 });
      }
      let body: Record<string, unknown>;
      try {
        body = (await req.json()) as Record<string, unknown>;
      } catch {
        return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
      }
      const answer = await portalAuthed(
        "POST",
        "/api/auth/security-question",
        session.token,
        body,
      );
      return NextResponse.json(answer.body, { status: answer.status });
    },
  };
}

/**
 * GET/POST /api/auth/branding — the company's own sign-in image.
 *
 * GET reads it back so the settings form can show what is already set;
 * POST replaces it, or clears it with `{ loginImage: null }`. Manager-only,
 * enforced on the portal side.
 */
export function brandingRoute() {
  return {
    async GET(req: NextRequest) {
      const session = currentSession(req);
      if (!session) {
        return NextResponse.json({ error: "Sign in first" }, { status: 401 });
      }
      const answer = await portalAuthed("GET", "/api/auth/branding", session.token);
      return NextResponse.json(answer.body, { status: answer.status });
    },
    async POST(req: NextRequest) {
      const session = currentSession(req);
      if (!session) {
        return NextResponse.json({ error: "Sign in first" }, { status: 401 });
      }
      let body: Record<string, unknown>;
      try {
        body = (await req.json()) as Record<string, unknown>;
      } catch {
        return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
      }
      const answer = await portalAuthed(
        "POST",
        "/api/auth/branding",
        session.token,
        body,
      );
      return NextResponse.json(answer.body, { status: answer.status });
    },
  };
}

/**
 * POST /api/auth/branding-lookup — the one thing the sign-in page may ask
 * before anybody has signed in: whose picture to show.
 *
 * Unauthenticated by necessity — nobody has a session yet — so it answers
 * with exactly two harmless things, a company name and an image, and answers
 * the same shape whether or not the identifier exists. This is not a
 * password check and must never become the place one is added: doing the
 * real check here would let this route answer "right identifier, wrong
 * password" by comparing response times or shapes, which `/api/auth/login`
 * is careful not to.
 */
export function brandingLookupRoute(config: RouteConfig) {
  return async function POST(req: NextRequest) {
    let body: Record<string, unknown>;
    try {
      body = (await req.json()) as Record<string, unknown>;
    } catch {
      return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
    }
    const identifier = String(body.identifier ?? "").trim();
    if (!identifier) {
      return NextResponse.json({ companyName: null, loginImage: null });
    }
    try {
      const answer = await portalPost("/api/auth/branding-lookup", {
        identifier,
        product: config.product,
      });
      return NextResponse.json(answer.body, { status: answer.status });
    } catch {
      // A network hiccup here should not block typing a password — only
      // skip the picture.
      return NextResponse.json({ companyName: null, loginImage: null });
    }
  };
}

/** Re-exported so a product's pages have one import for the whole session. */
export { PortalError };
