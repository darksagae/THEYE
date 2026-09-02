import { NextRequest, NextResponse } from "next/server";

import { audit, companyRefusal, findAccountByIdentifier, recordLogin } from "@/lib/accounts";
import { signToken, verifyPassword } from "@/lib/auth";
import { controlDb } from "@/lib/db";
import { companySlugFromHost } from "@/lib/host";

export const dynamic = "force-dynamic";

/**
 * POST /api/sync/bind-machine
 *   { username, password, machineId, machineName?, site? }
 *   -> { token, companyName, product, site }
 *
 * One-time: a till binds to its company here and keeps the token. Everything it
 * pushes afterwards goes through that token.
 *
 * This is what replaces handing every till a Postgres connection string. The
 * old design put a credential that could read *and drop* the company's whole
 * database into `pos_profile.json`, in plain text, beside the SMTP password —
 * on a machine that sits on a shop counter. A token scoped to one machine, that
 * an owner can revoke from the control app, is a different proposition.
 *
 * Modelled on nsb-access's own `/api/sync/bind-machine`, which is the same
 * shape for the same reason.
 */
export async function POST(req: NextRequest) {
  let body: {
    username?: string;
    identifier?: string;
    password?: string;
    machineId?: string;
    machineName?: string;
    site?: string;
  };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON" }, { status: 400 });
  }

  const identifier = String(body.identifier ?? body.username ?? "").trim();
  const password = String(body.password ?? "");
  const machineId = String(body.machineId ?? "").trim();
  const machineName = String(body.machineName ?? "").trim();
  const site = String(body.site ?? "main").trim() || "main";

  if (!identifier || !password) {
    return NextResponse.json(
      { error: "Username and password are required" },
      { status: 400 },
    );
  }
  if (!machineId) {
    return NextResponse.json(
      { error: "Machine identity is required" },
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

    // Binding at another company's address is refused rather than quietly
    // succeeding, for the same reason signing in there is: without this the
    // subdomain is a label, and a till pointed at the wrong address would sync
    // real sales into a stranger's dashboard.
    const addressed = companySlugFromHost(req.headers.get("host"));
    if (addressed !== null && addressed !== account.company.slug) {
      return NextResponse.json(
        {
          error:
            "That account does not belong to this address. Check the web " +
            "address the till is pointed at.",
        },
        { status: 403 },
      );
    }

    // A machine already bound to a *different* account in this company is
    // refused rather than re-pointed. Re-binding the same account is fine and
    // is what a reinstall does.
    const existing = (await controlDb()`
      SELECT account_id, status FROM machines
      WHERE company_id = ${account.company.id} AND machine_id = ${machineId}
      LIMIT 1
    `) as { account_id: number; status: string }[];

    if (existing[0] && Number(existing[0].account_id) !== account.id) {
      return NextResponse.json(
        {
          error:
            "This machine is already registered to another account. Remove " +
            "it from the control center first.",
          code: "machine_taken",
        },
        { status: 409 },
      );
    }

    await controlDb()`
      INSERT INTO machines (company_id, account_id, machine_id, name, site)
      VALUES (${account.company.id}, ${account.id}, ${machineId},
              ${machineName}, ${site})
      ON CONFLICT (company_id, machine_id) DO UPDATE
        SET account_id = EXCLUDED.account_id,
            name       = EXCLUDED.name,
            site       = EXCLUDED.site,
            status     = 'active',
            bound_at   = now()
    `;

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

    await recordLogin(account.id, "desktop");
    await audit(
      account.username,
      "machine_bound",
      `${account.company.name} · ${machineName || machineId}`,
    );

    return NextResponse.json({
      token,
      companyName: account.company.name,
      product: account.company.product,
      site,
    });
  } catch (e) {
    console.error("sync/bind-machine failed", e);
    return NextResponse.json(
      { error: "Portal could not complete the binding" },
      { status: 500 },
    );
  }
}
