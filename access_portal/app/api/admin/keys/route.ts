import { NextRequest, NextResponse } from "next/server";

import { adminAuthorized, generateLicenseKey } from "@/lib/auth";
import { PRODUCTS, audit } from "@/lib/accounts";
import { controlDb } from "@/lib/db";

export const runtime = "nodejs";

/**
 * License-key issuance for 7VoidLabs. Keys are what a buyer types into the
 * sign-up form at portal.theye.7void.uk, and they carry the product so the
 * portal knows which system that company runs.
 *
 *   POST /api/admin/keys  { product, issuedTo?, count?, expiresAt? } -> { keys }
 *   GET  /api/admin/keys                                            -> { keys }
 *
 * Both gated by `ADMIN_SECRET`.
 */
export async function POST(req: NextRequest) {
  if (!adminAuthorized(req)) {
    return NextResponse.json({ error: "not authorized" }, { status: 401 });
  }

  let body: {
    product?: string;
    issuedTo?: string;
    count?: number;
    expiresAt?: string;
  };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid JSON" }, { status: 400 });
  }

  const product = String(body.product ?? "");
  if (!PRODUCTS.includes(product as (typeof PRODUCTS)[number])) {
    return NextResponse.json(
      { error: `product must be one of: ${PRODUCTS.join(", ")}` },
      { status: 400 },
    );
  }

  const count = Math.min(Math.max(Number(body.count ?? 1), 1), 50);
  const issuedTo = String(body.issuedTo ?? "");
  const expiresAt = body.expiresAt ? new Date(body.expiresAt) : null;
  if (expiresAt && Number.isNaN(expiresAt.getTime())) {
    return NextResponse.json({ error: "invalid expiresAt" }, { status: 400 });
  }

  try {
    const sql = controlDb();
    const keys: string[] = [];
    for (let i = 0; i < count; i++) {
      const key = generateLicenseKey();
      await sql`
        INSERT INTO license_keys (key, product, issued_to, expires_at)
        VALUES (${key}, ${product}, ${issuedTo},
                ${expiresAt ? expiresAt.toISOString() : null})
      `;
      keys.push(key);
    }
    await audit("admin", "issue_keys", `${count} x ${product} -> ${issuedTo}`);
    return NextResponse.json({ product, issuedTo, keys });
  } catch (e) {
    console.error("admin/keys POST failed", e);
    return NextResponse.json(
      { error: e instanceof Error ? e.message : "could not issue keys" },
      { status: 500 },
    );
  }
}

export async function GET(req: NextRequest) {
  if (!adminAuthorized(req)) {
    return NextResponse.json({ error: "not authorized" }, { status: 401 });
  }
  try {
    const keys = await controlDb()`
      SELECT k.key, k.product, k.issued_to, k.redeemed_at, k.expires_at,
             k.created_at, c.name AS company
      FROM license_keys k
      LEFT JOIN companies c ON c.id = k.company_id
      ORDER BY k.created_at DESC
      LIMIT 500
    `;
    return NextResponse.json({ keys });
  } catch (e) {
    console.error("admin/keys GET failed", e);
    return NextResponse.json(
      { error: e instanceof Error ? e.message : "could not list keys" },
      { status: 500 },
    );
  }
}
