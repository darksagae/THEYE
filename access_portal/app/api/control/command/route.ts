import { NextRequest, NextResponse } from "next/server";

import { companyDbFor, controlDb } from "@/lib/db";
import { currentClaims } from "@/lib/auth";
import { hostCompanyMismatch } from "@/lib/host";
import { CommandRefused, enqueue, machineAtSite } from "@/lib/commands";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

/**
 * POST /api/control/command  { command, machine? | branch?, ...fields }
 *
 * The write half of the control surface. Everything under `/api/control` until
 * now was a GET: an owner could watch their business from anywhere and change
 * nothing about it.
 *
 * The instruction is validated here, stored, and carried out by the counter
 * machine on its next sync. The answer says which machine has it, because
 * "recorded" and "recorded at the counter" are different claims and only the
 * second one is true yet.
 */
export async function POST(req: NextRequest) {
  const claims = currentClaims(req);
  if (!claims) {
    return NextResponse.json(
      { error: "Session expired — sign in again" },
      { status: 401 },
    );
  }
  if (hostCompanyMismatch(req, claims.slug)) {
    return NextResponse.json(
      { error: "That sign-in does not belong to this address" },
      { status: 403 },
    );
  }

  let body: Record<string, unknown>;
  try {
    body = (await req.json()) as Record<string, unknown>;
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const command = String(body.command ?? "").trim();
  const sql = controlDb();

  try {
    // Either a machine named outright, or a site to resolve one from. The web
    // offers branches because that is the word on every other page; the
    // control apps know machine ids.
    let machineId = String(body.machine ?? "").trim() || null;
    const branch = String(body.branch ?? "").trim();
    if (!machineId && branch) {
      machineId = await machineAtSite(sql, claims.cid, branch);
      if (!machineId) {
        return NextResponse.json(
          {
            error:
              `No machine at ${branch} has synced yet, so there is nothing ` +
              `to carry this to.`,
          },
          { status: 409 },
        );
      }
    }

    const queued = await enqueue(sql, claims, command, body, machineId, async (
      table,
    ) => {
      // Asked of the company's own mirror rather than of a hard-coded list of
      // which products keep what. The mirror is what the machine pushed, and
      // that is the same question one step closer to its answer.
      const rows = (await (
        await companyDbFor(claims.cid)
      )(
        `SELECT 1 FROM information_schema.tables
          WHERE table_schema = current_schema() AND table_name = $1`,
        [table],
      )) as unknown[];
      return rows.length > 0;
    });
    return NextResponse.json({ ok: true, ...queued });
  } catch (e) {
    if (e instanceof CommandRefused) {
      return NextResponse.json({ error: e.message }, { status: e.status });
    }
    console.error("control/command failed", e);
    return NextResponse.json(
      { error: "Portal could not queue that instruction" },
      { status: 500 },
    );
  }
}
