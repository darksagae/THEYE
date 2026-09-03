import { NextRequest, NextResponse } from "next/server";

import { companyDbFor } from "@/lib/db";
import { MirrorRefused, TableMirror, type TableShape } from "@/lib/mirror";
import { requireMachine, touchMachine } from "@/lib/sync-auth";

export const dynamic = "force-dynamic";

/**
 * POST /api/sync/tables   { tables: TableShape[] }  ->  { ready, refused }
 *
 * The till declares the shape of everything it intends to push; the portal
 * makes the cloud side match and answers with what it will accept.
 *
 * Doing the DDL here rather than on the till is the point of the rewrite. The
 * till reads `PRAGMA table_info` and posts it — it composes no SQL, holds no
 * credential, and cannot reach a table it was not granted. Every decision that
 * can be got wrong is made in `lib/mirror.ts`, which is the same code the Dart
 * side used to run, ported with its cases.
 *
 * A refusal is per table and never fatal: a product that names one table it
 * should not still syncs the rest, and is told which one and why.
 */
export async function POST(req: NextRequest) {
  const who = await requireMachine(req);
  if (who instanceof NextResponse) return who;

  let body: { tables?: TableShape[]; site?: string; siteName?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const shapes = Array.isArray(body.tables) ? body.tables : [];
  if (shapes.length === 0) {
    return NextResponse.json({ error: "No tables declared" }, { status: 400 });
  }

  const sql = await companyDbFor(who.claims.cid);
  const ready: string[] = [];
  const refused: { table: string; reason: string }[] = [];

  // The site registry, which is how the control app lists and labels the
  // tills. The sync used to create this itself, back when it could run DDL;
  // it belongs on this side now along with the rest of the schema.
  //
  // The name is whatever the till calls itself, but the id is the one the
  // token's machine binding carries — a till cannot relabel itself as another.
  try {
    await sql(
      `CREATE TABLE IF NOT EXISTS "branches"
         (branch_id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '')`,
    );
    await sql(
      `INSERT INTO "branches" (branch_id, name) VALUES ($1, $2)
         ON CONFLICT (branch_id) DO UPDATE SET name = EXCLUDED.name`,
      [who.site, String(body.siteName ?? who.site)],
    );
  } catch (e) {
    console.error("sync/tables could not record the site", e);
  }

  for (const shape of shapes) {
    const name = String(shape?.table ?? "").trim();
    if (!name) {
      refused.push({ table: "", reason: "A table needs a name" });
      continue;
    }
    try {
      const mirror = TableMirror.fromShape(shape);
      await sql(mirror.createTable());

      // What the cloud copy has now — which is not necessarily what this
      // version of the product has. A column added in a schema bump reaches an
      // existing table only here: CREATE TABLE IF NOT EXISTS does nothing to a
      // table that already exists, and because the insert names every column,
      // missing one made every push after the bump fail for ever.
      const columns = (await sql(
        `SELECT column_name FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = $1`,
        [name],
      )) as { column_name: string }[];

      const existing = new Set(columns.map((c) => c.column_name));
      for (const statement of mirror.addMissingColumns(existing)) {
        await sql(statement);
      }
      ready.push(name);
    } catch (e) {
      if (e instanceof MirrorRefused) {
        refused.push({ table: name, reason: e.message });
        continue;
      }
      console.error(`sync/tables failed for ${name}`, e);
      refused.push({
        table: name,
        reason: "The portal could not prepare this table",
      });
    }
  }

  await touchMachine(who.claims.cid, who.machineId);
  return NextResponse.json({ ready, refused, site: who.site });
}
