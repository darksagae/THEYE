/**
 * Who is allowed to push, and as which company.
 *
 * Shared by every `/api/sync/*` route so the three of them cannot drift on the
 * question that matters: a till presents a token, and the database it writes to
 * comes from that token's `db` claim — never from anything in the request body.
 * That is the same rule `/api/control/[resource]` already follows for reads,
 * and it is the reason a till no longer needs a Postgres credential at all.
 */

import { NextRequest, NextResponse } from "next/server";

import { currentClaims, type Claims } from "./auth.ts";
import { controlDb } from "./db.ts";
import { hostCompanyMismatch } from "./host.ts";

/** A machine that has bound, with the claims it syncs under. */
export interface SyncCaller {
  claims: Claims;
  machineId: string;
  site: string;
}

/**
 * The machine identity travels in a header rather than the body, because two of
 * the three sync routes take a body that is entirely the till's own data and
 * mixing identity into it invites reading identity from the wrong place.
 */
export const MACHINE_HEADER = "x-theye-machine";

/**
 * Resolves the caller, or the response to send instead.
 *
 * Returns a `NextResponse` on refusal rather than throwing, so each route reads
 * as a straight line: `const who = await requireMachine(req); if (who instanceof
 * NextResponse) return who;`
 */
export async function requireMachine(
  req: NextRequest,
): Promise<SyncCaller | NextResponse> {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json(
      { error: "This machine is not signed in — bind it again" },
      { status: 401 },
    );
  }

  // The subdomain names a company; the token says which company the caller
  // belongs to. Where they disagree the answer is no. The token stays the
  // authority over *what* is written, so this can only narrow access.
  if (hostCompanyMismatch(req, claims.slug)) {
    return NextResponse.json(
      { error: "That sign-in does not belong to this address" },
      { status: 403 },
    );
  }

  const machineId = (req.headers.get(MACHINE_HEADER) ?? "").trim();
  if (!machineId) {
    return NextResponse.json(
      { error: "Machine identity is required" },
      { status: 400 },
    );
  }

  const rows = (await controlDb()`
    SELECT machine_id, site, status
    FROM machines
    WHERE company_id = ${claims.cid} AND machine_id = ${machineId}
    LIMIT 1
  `) as { machine_id: string; site: string; status: string }[];

  const machine = rows[0];
  if (!machine) {
    // A token that outlived its binding — the machine was removed from the
    // company. Saying so plainly is what makes revocation usable.
    return NextResponse.json(
      { error: "This machine is no longer registered to the company" },
      { status: 403 },
    );
  }
  if (machine.status !== "active") {
    return NextResponse.json(
      { error: "This machine has been suspended" },
      { status: 403 },
    );
  }

  return { claims, machineId, site: machine.site || "main" };
}

/** Records that a machine was heard from, for the control app's benefit. */
export async function touchMachine(
  companyId: number,
  machineId: string,
): Promise<void> {
  try {
    await controlDb()`
      UPDATE machines SET last_seen_at = now()
      WHERE company_id = ${companyId} AND machine_id = ${machineId}
    `;
  } catch {
    // Presence is a convenience. A till that pushed its sales successfully has
    // done the thing that matters, and failing the push because the clock could
    // not be written would be the wrong trade.
  }
}
