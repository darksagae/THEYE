import { redirect } from "next/navigation";
import Link from "next/link";

import { currentSession } from "@/lib/current-user";
import { PRODUCT_LABELS } from "@/lib/accounts";
import { companyConnectionString, companyDb, controlDb } from "@/lib/db";
import { overview } from "@/lib/reports";
import SignOutButton from "./sign-out-button";
import Reveal from "./reveal";

export const metadata = { title: "Dashboard — THEYE Access Portal" };

/**
 * A figure the company has not got is nought, not `NaN`.
 *
 * `overview` omits a key entirely when the table behind it does not exist —
 * which is every key on the day a company signs up, before its till has
 * synced anything. `Math.round(undefined)` is `NaN`, so the first screen a
 * new customer ever saw read "UGX NaN" four times over, directly above a
 * paragraph telling them everything was zero so far. Found on a real signup,
 * not by reading this.
 */
const UGX = (n: number | null | undefined) =>
  `UGX ${Math.round(Number(n ?? 0) || 0).toLocaleString("en-UG")}`;

export default async function Dashboard() {
  const session = await currentSession();
  if (!session) redirect("/login");

  const rows = (await controlDb()`
    SELECT product, slug, db_role, db_password
    FROM companies WHERE id = ${session.cid}
  `) as Record<string, unknown>[];
  const company = rows[0];
  const product = String(company?.product ?? "");
  const dbRole = company?.db_role ? String(company.db_role) : "";
  const dbPassword = company?.db_password ? String(company.db_password) : "";
  const slug = String(company?.slug ?? "");

  // The database is empty until the till first syncs; `overview` reports zeros
  // for tables that don't exist yet rather than throwing.
  let stats: Awaited<ReturnType<typeof overview>> | null = null;
  let statsError: string | null = null;
  try {
    stats = await overview(companyDb(session.db));
  } catch {
    statsError = "Could not read your company database. Try again shortly.";
  }
  const neverSynced =
    stats !== null &&
    Object.values(stats).every((v) => Number(v ?? 0) === 0);

  return (
    <main className="wrap">
      <div className="topbar">
        <div>
          <h1>{session.company}</h1>
          <p className="lede">
            {PRODUCT_LABELS[product] ?? product} · signed in as {session.sub}
          </p>
        </div>
        <SignOutButton />
      </div>

      <h2>Live overview</h2>
      {stats ? (
        <>
          {/*
            Tiles rather than a description list. As a <dl> the label and the
            figure were the same size, so the six numbers somebody opens this
            page to read were the hardest thing on it to read.
          */}
          <div className="tiles">
            <dl className="tile">
              <dt>Sales today</dt>
              <dd>{UGX(stats.salesToday)}</dd>
            </dl>
            <dl className="tile">
              <dt>Sales this week</dt>
              <dd>{UGX(stats.salesWeek)}</dd>
            </dl>
            <dl className="tile">
              <dt>Debtors outstanding</dt>
              <dd>{UGX(stats.loansOutstanding)}</dd>
            </dl>
            <dl className="tile">
              <dt>Expenses this month</dt>
              <dd>{UGX(stats.expensesMonth)}</dd>
            </dl>
            {/* The one figure that is a problem when it is not zero. */}
            <dl className={stats.lowStock > 0 ? "tile tile--warn" : "tile"}>
              <dt>Low-stock items</dt>
              <dd>{stats.lowStock}</dd>
            </dl>
            <dl className="tile">
              <dt>Staff on shift</dt>
              <dd>{stats.onShift}</dd>
            </dl>
          </div>
          {neverSynced && (
            <p className="notice" style={{ marginTop: 14 }}>
              All zero so far. If your till has been selling, turn on online (or
              offline+online) mode in the main system&apos;s setup wizard and run
              a sync so its figures reach the cloud.
            </p>
          )}
        </>
      ) : (
        <div className="panel">
          <p className="muted">{statsError}</p>
        </div>
      )}

      <h2>Connect your system</h2>
      <div className="panel">
        <p className="muted">
          Paste this into the setup wizard&apos;s cloud database field in the
          main system, then sign in to the control app with the same username
          and password you used here. Treat it like a password — it grants full
          access to your company&apos;s data.
        </p>
        {dbRole && dbPassword ? (
          <Reveal
            value={companyConnectionString(session.db, dbRole, dbPassword)}
          />
        ) : (
          <p className="notice">
            This workspace has no scoped database login yet. Ask 7VoidLabs to
            re-provision it.
          </p>
        )}
        <dl className="kv">
          <dt>Control app portal URL</dt>
          {/*
            Your company's own address. One portal serves every company behind
            a wildcard record, and the subdomain is what says which company —
            so a sign-in only works here, not at anybody else's address. If you
            buy your own domain later, it points at the same place and this
            line changes; nothing else does.
          */}
          <dd>https://{slug}.7void.uk</dd>
          <dt>Manager username</dt>
          <dd>{session.sub}</dd>
          <dt>Workspace</dt>
          <dd>{session.db}</dd>
        </dl>
      </div>

      <h2>Machines</h2>
      <div className="panel">
        <p className="muted">
          See every desk that&apos;s synced with this company, and how long
          since each one last actually sold something — the way to tell a
          machine has a problem instead of guessing.
        </p>
        <div className="btn-row">
          <Link href="/dashboard/machines">
            <button type="button">View machines</button>
          </Link>
        </div>
      </div>

      <h2>Downloads</h2>
      <div className="panel">
        <p className="muted">
          Installers for {PRODUCT_LABELS[product] ?? product} and its control
          app are on <a href="https://theye.7void.uk">theye.7void.uk</a>.
        </p>
      </div>
    </main>
  );
}
