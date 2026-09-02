import { NextRequest, NextResponse } from "next/server";

import { controlDb } from "@/lib/db";
import { requireMachine, touchMachine } from "@/lib/sync-auth";

export const dynamic = "force-dynamic";

/**
 * GET  /api/sync/commands            -> { commands: [...] }
 * POST /api/sync/commands  { ids }   -> { acknowledged }
 *
 * The downlink THEYE has never had. Until now the cloud could only be written
 * to by the till and read by the control app; an owner who wanted to do
 * anything *to* a till — sign it out, make it re-send everything, tell it the
 * subscription lapsed — had no way to say so.
 *
 * A queue rather than a push, because a till on a Ugandan shop counter is
 * behind whatever NAT its ISP gave it and is frequently offline. It asks on its
 * next sync, which it was doing anyway.
 *
 * Commands are marked delivered only when the till says it has them, so a
 * dropped reply costs a repeat rather than a lost instruction.
 */
export async function GET(req: NextRequest) {
  const who = await requireMachine(req);
  if (who instanceof NextResponse) return who;

  try {
    // Either addressed to this machine or to the whole company. Oldest first:
    // "re-send everything" then "sign out" means something different from the
    // other order.
    const rows = (await controlDb()`
      SELECT id, command, payload, created_at
      FROM sync_commands
      WHERE company_id = ${who.claims.cid}
        AND delivered_at IS NULL
        AND (machine_id IS NULL OR machine_id = ${who.machineId})
      ORDER BY id
      LIMIT 50
    `) as { id: number; command: string; payload: unknown }[];

    await touchMachine(who.claims.cid, who.machineId);
    return NextResponse.json({ commands: rows });
  } catch (e) {
    console.error("sync/commands read failed", e);
    return NextResponse.json(
      { error: "Portal could not read the command queue" },
      { status: 500 },
    );
  }
}

/** The till acknowledging what it has actually carried out. */
export async function POST(req: NextRequest) {
  const who = await requireMachine(req);
  if (who instanceof NextResponse) return who;

  let body: { ids?: unknown };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const ids = (Array.isArray(body.ids) ? body.ids : [])
    .map((v) => Number(v))
    .filter((n) => Number.isInteger(n) && n > 0);

  if (ids.length === 0) {
    return NextResponse.json({ acknowledged: 0 });
  }

  try {
    // Scoped to the caller's own company, so an acknowledgement can only ever
    // clear a command that was addressed to it.
    const done = (await controlDb()`
      UPDATE sync_commands SET delivered_at = now()
      WHERE company_id = ${who.claims.cid}
        AND delivered_at IS NULL
        AND (machine_id IS NULL OR machine_id = ${who.machineId})
        AND id = ANY(${ids}::bigint[])
      RETURNING id
    `) as { id: number }[];

    return NextResponse.json({ acknowledged: done.length });
  } catch (e) {
    console.error("sync/commands ack failed", e);
    return NextResponse.json(
      { error: "Portal could not update the command queue" },
      { status: 500 },
    );
  }
}
