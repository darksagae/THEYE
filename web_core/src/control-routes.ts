/**
 * The write half of a product web's API, as handlers each product mounts.
 *
 * The same arrangement as `auth-routes.ts` and for the same reason: thirteen
 * webs, one copy. A product's `app/api/control/command/route.ts` is one line.
 *
 * These exist because the browser cannot call the portal itself — the portal's
 * cookie is `SameSite=Lax` and a cross-site `fetch` would arrive
 * unauthenticated. So the browser posts to its own origin, this reads the
 * first-party cookie, and the call goes on with a Bearer token from the
 * server. The token never reaches the page.
 */

import { NextRequest, NextResponse } from "next/server";

import { PortalError, command, machines, outbox } from "./portal.ts";
import { WEB_SESSION_COOKIE, sessionFrom } from "./session.ts";

/** The session, or the 401 to return instead. */
function need(req: NextRequest) {
  const session = sessionFrom(req.cookies.get(WEB_SESSION_COOKIE)?.value);
  if (!session) {
    return NextResponse.json(
      { error: "Your session has ended. Sign in again." },
      { status: 401 },
    );
  }
  return session;
}

/** The portal's own refusal, kept verbatim — it is written for the reader. */
function failed(e: unknown) {
  if (e instanceof PortalError) {
    return NextResponse.json({ error: e.message }, { status: e.status });
  }
  return NextResponse.json(
    { error: "Could not reach the portal. Check your connection." },
    { status: 502 },
  );
}

/**
 * POST /api/control/command — ask a counter machine to do something.
 *
 * Nothing is validated here. The portal owns the catalogue, the role gate and
 * every field rule, because this handler exists thirteen times and a check
 * that lives in thirteen places is a check that will disagree with itself. All
 * this does is attach the session.
 */
export function commandRoute() {
  return async function POST(req: NextRequest) {
    const session = need(req);
    if (session instanceof NextResponse) return session;

    let body: Record<string, unknown>;
    try {
      body = (await req.json()) as Record<string, unknown>;
    } catch {
      return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
    }

    try {
      return NextResponse.json(await command(session, body));
    } catch (e) {
      return failed(e);
    }
  };
}

/** GET /api/control/outbox — what is still on its way to a counter. */
export function outboxRoute() {
  return async function GET(req: NextRequest) {
    const session = need(req);
    if (session instanceof NextResponse) return session;
    try {
      return NextResponse.json(await outbox(session));
    } catch (e) {
      return failed(e);
    }
  };
}

/** GET /api/control/machines — the counters a command can be addressed to. */
export function machinesRoute() {
  return async function GET(req: NextRequest) {
    const session = need(req);
    if (session instanceof NextResponse) return session;
    try {
      return NextResponse.json(await machines(session));
    } catch (e) {
      return failed(e);
    }
  };
}
