import { redirect } from "next/navigation";
import Link from "next/link";

import { currentSession } from "@/lib/current-user";
import { controlDb } from "@/lib/db";

export const metadata = { title: "Machines — THEYE Access Portal" };

interface MachineRow {
  machine_id: string;
  name: string;
  site: string;
  last_seen_at: string | null;
}

// A machine that has gone quiet for less than this is "recent" -- normal
// gaps (closed overnight, a slow morning) shouldn't read as a problem. Past
// it, something is worth checking: the app isn't running, the network's
// down, or the PC itself is off.
const STALE_HOURS = 24;

function timeAgo(iso: string | null): { text: string; hours: number | null } {
  if (!iso) return { text: "Never synced", hours: null };
  const then = new Date(iso).getTime();
  const hours = (Date.now() - then) / 3_600_000;
  if (hours < 1) return { text: "Just now", hours };
  if (hours < 24) return { text: `${Math.round(hours)}h ago`, hours };
  const days = Math.round(hours / 24);
  return { text: `${days} day${days === 1 ? "" : "s"} ago`, hours };
}

export default async function Machines() {
  const session = await currentSession();
  if (!session) redirect("/login");

  let rows: MachineRow[] = [];
  let error: string | null = null;
  try {
    rows = (await controlDb()`
      SELECT machine_id, name, site, last_seen_at
        FROM machines
       WHERE company_id = ${session.cid} AND status = 'active'
       ORDER BY site, name, machine_id
    `) as MachineRow[];
  } catch {
    error = "Could not read the machine list. Try again shortly.";
  }

  const staleCount = rows.filter(
    (r) => (timeAgo(r.last_seen_at).hours ?? Infinity) >= STALE_HOURS,
  ).length;

  return (
    <main className="wrap">
      <div className="topbar">
        <div>
          <h1>Machines</h1>
          <p className="lede">
            Every desk bound to {session.company} — and how long since it
            actually sold something and the sale reached here.
          </p>
        </div>
        <div className="btn-row">
          <Link href="/dashboard">
            <button type="button" className="secondary">
              ← Dashboard
            </button>
          </Link>
        </div>
      </div>

      {error ? (
        <div className="panel">
          <p className="muted">{error}</p>
        </div>
      ) : rows.length === 0 ? (
        <div className="panel">
          <p className="muted">
            No machine has bound to this company yet. Sign in to a desk&apos;s
            copy of the main system in Online or Offline+Online mode and it
            will appear here the first time it syncs.
          </p>
        </div>
      ) : (
        <>
          {staleCount > 0 && (
            <p className="notice" style={{ marginTop: 14 }}>
              {staleCount} machine{staleCount === 1 ? " hasn't" : "s haven't"}{" "}
              been heard from in over {STALE_HOURS} hours — worth checking on
              in person.
            </p>
          )}
          <ul className="rows" style={{ marginTop: 20 }}>
            {rows.map((r) => {
              const ago = timeAgo(r.last_seen_at);
              const stale = (ago.hours ?? Infinity) >= STALE_HOURS;
              return (
                <li key={r.machine_id}>
                  <span>{r.site}</span>
                  <span style={{ flex: 1 }}>{r.name || r.machine_id}</span>
                  <span
                    className={stale ? undefined : "muted"}
                    style={stale ? { color: "var(--danger)" } : undefined}
                  >
                    {ago.text}
                  </span>
                </li>
              );
            })}
          </ul>
        </>
      )}

      <p className="muted" style={{ marginTop: 24, fontSize: 13 }}>
        &quot;Heard from&quot; means that desk&apos;s own copy of the main
        system successfully pushed a sale here — not whether Excel or
        anything else was opened on it. A quiet machine that&apos;s still
        genuinely working (offline all day, say) will catch up and clear
        itself the next time it syncs.
      </p>
    </main>
  );
}
