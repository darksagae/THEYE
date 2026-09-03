import { NextRequest, NextResponse } from "next/server";

import { signToken, verifyPassword } from "@/lib/auth";
import { audit, companyRefusal, findAccountByIdentifier, recordLogin } from "@/lib/accounts";
import { controlDb } from "@/lib/db";
import { companySlugFromHost } from "@/lib/host";

export const runtime = "nodejs";

/**
 * POST /api/control/login  { username, password }  ->  { token, companyName }
 *
 * The products' control apps sign in here. Credentials are the portal account
 * created at portal.theye.7void.uk — **not** the till's local `staff` table.
 * That distinction matters: the local table keeps `password_plain` so a manager
 * can read staff credentials back in-app, which is fine on a counter PC but
 * must never be what an internet-facing login checks against.
 *
 * The returned token carries the company's own database, so every subsequent
 * `/api/control/*` read is pinned to that tenant.
 */
export async function POST(req: NextRequest) {
  let body: { username?: string; password?: string; identifier?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid JSON" }, { status: 400 });
  }

  const identifier = String(body.username ?? body.identifier ?? "").trim();
  const password = String(body.password ?? "");
  if (!identifier || !password) {
    return NextResponse.json(
      { error: "username and password are required" },
      { status: 400 },
    );
  }

  try {
    const account = await findAccountByIdentifier(identifier);
    if (!account || !verifyPassword(password, account.password_hash)) {
      return NextResponse.json(
        { error: "Incorrect username or password" },
        { status: 401 },
      );
    }
    if (account.status !== "active") {
      return NextResponse.json(
        { error: "That account has been disabled" },
        { status: 403 },
      );
    }
    // Suspended, or the subscription lapsed. One function for all three
    // doors: a company refused at the web and served at the till is worse
    // than one refused everywhere, because the owner concludes the web broke.
    const refused = companyRefusal(account.company);
    if (refused) {
      return NextResponse.json({ error: refused }, { status: 403 });
    }
    // Signing in at another company's address is refused rather than quietly
    // succeeding. Without this the subdomain is a label: the same credentials
    // would work identically at every company's address, and a control app
    // pointed at the wrong one would sign in and show the right data under the
    // wrong name.
    const addressed = companySlugFromHost(req.headers.get("host"));
    if (addressed !== null && addressed !== account.company.slug) {
      return NextResponse.json(
        {
          error:
            "That account does not belong to this address. Check the web " +
            "address the app is pointed at.",
        },
        { status: 403 },
      );
    }
    // The control centre is the manager's view of the whole company.
    if (account.role !== "manager" && account.role !== "owner") {
      return NextResponse.json(
        { error: "Control center access is limited to the manager account" },
        { status: 403 },
      );
    }

    const token = signToken({
      sub: account.username,
      aid: account.id,
      cid: account.company.id,
      company: account.company.name,
      slug: account.company.slug,
      db: account.company.db_name,
      role: account.role,
      product: account.company.product,
    });

    await recordLogin(account.id, "web");
    await audit(account.username, "control_login", account.company.name);

    // Where this person's own records live.
    //
    // A guest signing in at somebody else's counter must pull *their* site,
    // not the host machine's — the pull route defaults to the caller's own
    // machine, and for a guest that is the borrowed one. Without this a guest
    // would be seeded with the host's takings, which is the exact thing guest
    // mode exists to prevent.
    //
    // "main" when they have no machine assigned yet: a single-site company
    // never sets one, and that is the default every till binds under.
    const home = (await controlDb()`
      SELECT m.site
      FROM accounts a
      JOIN machines m
        ON m.company_id = a.company_id AND m.machine_id = a.assigned_machine_id
      WHERE a.id = ${account.id}
      LIMIT 1
    `) as { site: string }[];

    return NextResponse.json({
      token,
      companyName: account.company.name,
      product: account.company.product,
      site: home[0]?.site || "main",
    });
  } catch (e) {
    console.error("control/login failed", e);
    return NextResponse.json(
      { error: "Portal could not reach the company database" },
      { status: 500 },
    );
  }
}
