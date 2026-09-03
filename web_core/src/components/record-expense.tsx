"use client";

/**
 * Recording an expense from away from the counter.
 *
 * The first thing any THEYE web can *do* rather than show. Every page before
 * this one was a GET: an owner in Kampala could watch a shop in Kabale all day
 * and change nothing about it, and the only way to enter a figure was to be
 * standing at the machine.
 *
 * ## Why it says "sent to the counter" and not "saved"
 *
 * It is not saved yet, and saying so would be a lie people plan around. The
 * mirror is keyed on `(branch, id)` and only the counter machine's SQLite may
 * allocate that id, so the entry is queued, collected by the machine on its
 * next sync, written there, and pushed back — at which point it appears in the
 * table below like any other expense, because by then that is what it is.
 *
 * On a shop connection that is under a minute. On a machine that is off it is
 * whenever the machine is next opened. The waiting list is shown for exactly
 * that reason: an entry that is queued but not yet arrived would otherwise be
 * simply absent, and absent reads as failed. Somebody types it again.
 */

import { useCallback, useEffect, useState } from "react";

interface Machine {
  machineId: string;
  name: string;
  site: string;
  lastSeenAt: string | null;
}

interface Waiting {
  id: number;
  description: string;
  machineId: string | null;
  createdAt: string;
  amount?: number;
}

/** "yesterday", "3 hours ago" — a machine's last sync, in words. */
function ago(when: string | null): string {
  if (!when) return "has never synced";
  const seconds = (Date.now() - new Date(when).getTime()) / 1000;
  if (!Number.isFinite(seconds)) return "has never synced";
  if (seconds < 120) return "syncing now";
  if (seconds < 5400) return `last synced ${Math.round(seconds / 60)} min ago`;
  if (seconds < 172800) return `last synced ${Math.round(seconds / 3600)} h ago`;
  return `last synced ${Math.round(seconds / 86400)} days ago`;
}

function formatter(money?: { locale: string; currency: string }) {
  if (!money) return (n: number) => n.toLocaleString();
  const fmt = new Intl.NumberFormat(money.locale, {
    style: "currency",
    currency: money.currency,
    maximumFractionDigits: 0,
  });
  return (n: number) => fmt.format(n);
}

export function RecordExpense({
  role,
  money,
}: {
  role: string;
  /**
   * The product's locale and currency, so a figure waiting to be sent reads
   * exactly like the figures in the table under it.
   *
   * Without it the list showed `Expense: Generator fuel (40000)` directly
   * above a row reading `USh 40,000` — the same number written two ways, on
   * one page, with the raw one on the entry the reader is least sure about.
   *
   * Two strings and not the product's `formatMoney` function, because this is
   * a client component and props reach it as JSON: handing it a function
   * throws at render, which `next build` does not catch and a person visiting
   * the page does.
   */
  money?: { locale: string; currency: string };
}) {
  const manager = role === "manager" || role === "owner" || role === "admin";

  const [machines, setMachines] = useState<Machine[] | null>(null);
  const [waiting, setWaiting] = useState<Waiting[]>([]);
  const [machine, setMachine] = useState("");
  const [description, setDescription] = useState("");
  const [category, setCategory] = useState("");
  const [amount, setAmount] = useState("");
  const [error, setError] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const formatMoney = formatter(money);

  const refresh = useCallback(async () => {
    try {
      const res = await fetch("/api/control/outbox");
      if (res.ok) setWaiting((await res.json()) as Waiting[]);
    } catch {
      // Not knowing what is queued is smaller than a page that will not
      // render. The form still works.
    }
  }, []);

  useEffect(() => {
    fetch("/api/control/machines")
      .then((r) => (r.ok ? r.json() : []))
      .then((list: Machine[]) => {
        setMachines(list);
        // One counter is the common case and picking it is not a decision.
        if (list.length === 1) setMachine(list[0].machineId);
      })
      .catch(() => setMachines([]));
    void refresh();
  }, [refresh]);

  if (!manager) return null;

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError("");
    setNote("");
    try {
      const res = await fetch("/api/control/command", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          command: "record_expense",
          machine,
          description,
          category,
          amount,
        }),
      });
      const parsed = (await res.json().catch(() => ({}))) as Record<
        string,
        unknown
      >;
      if (!res.ok) {
        setError(String(parsed.error ?? "That could not be sent."));
        return;
      }
      const where = machines?.find((m) => m.machineId === machine);
      setNote(
        `Sent to ${where?.name ?? "the counter"}. It will appear below once ` +
          `that machine has recorded it.`,
      );
      setDescription("");
      setCategory("");
      setAmount("");
      await refresh();
    } catch {
      setError("Could not reach the server. Check your connection.");
    } finally {
      setBusy(false);
    }
  }

  // A company with no bound machine cannot be sent to, and the form would
  // refuse every submission. Saying why beats four disabled fields.
  if (machines !== null && machines.length === 0) {
    return (
      <form className="glass-card">
        <h2 className="glass-card__title">Record an expense</h2>
        <p className="glass-card__note">
          No counter machine has been linked to this company yet. Open the app
          on the machine and link it from Settings, and this form will be able
          to send to it.
        </p>
      </form>
    );
  }

  return (
    <form className="glass-card" onSubmit={submit}>
      <h2 className="glass-card__title">Record an expense</h2>
      <p className="glass-card__note">
        Entered here, written at the counter. The machine picks it up on its
        next sync and it appears in the list below — it is not in the books
        until the machine that holds them has it.
      </p>

      {machines !== null && machines.length > 1 && (
        <>
          <label className="glass-label" htmlFor="machine" style={{ marginTop: 16 }}>
            Which counter
          </label>
          <select
            id="machine"
            className="glass-input"
            value={machine}
            onChange={(e) => setMachine(e.target.value)}
            required
          >
            <option value="">Choose a machine…</option>
            {machines.map((m) => (
              <option key={m.machineId} value={m.machineId}>
                {m.site} — {m.name} ({ago(m.lastSeenAt)})
              </option>
            ))}
          </select>
        </>
      )}

      <label className="glass-label" htmlFor="description" style={{ marginTop: 16 }}>
        What it was for
      </label>
      <input
        id="description"
        className="glass-input"
        value={description}
        onChange={(e) => setDescription(e.target.value)}
        maxLength={200}
        required
      />

      <label className="glass-label" htmlFor="category" style={{ marginTop: 16 }}>
        Category
      </label>
      <input
        id="category"
        className="glass-input"
        value={category}
        onChange={(e) => setCategory(e.target.value)}
        placeholder="general"
        maxLength={60}
      />

      <label className="glass-label" htmlFor="amount" style={{ marginTop: 16 }}>
        Amount
      </label>
      <input
        id="amount"
        className="glass-input"
        // `inputMode` rather than `type="number"`, which on a phone gives a
        // spinner that changes the figure on a stray scroll.
        inputMode="decimal"
        value={amount}
        onChange={(e) => setAmount(e.target.value)}
        required
      />

      {error && (
        <p className="glass-error" style={{ marginTop: 16 }} role="alert">
          {error}
        </p>
      )}
      {note && (
        <p className="glass-card__note" style={{ marginTop: 16 }} role="status">
          {note}
        </p>
      )}

      <button
        type="submit"
        className="glass-button glass-button--primary"
        style={{ marginTop: 20 }}
        disabled={busy}
      >
        {busy ? "Sending…" : "Send to the counter"}
      </button>

      {waiting.length > 0 && (
        <div style={{ marginTop: 24 }}>
          <h3 className="glass-label">On its way to the counter</h3>
          <ul className="glass-card__note" style={{ marginTop: 8, paddingLeft: 18 }}>
            {waiting.map((w) => (
              <li key={w.id}>
                {w.description}
                {typeof w.amount === "number" ? ` — ${formatMoney(w.amount)}` : ""}
                {w.machineId ? ` → ${w.machineId}` : ""}
              </li>
            ))}
          </ul>
        </div>
      )}
    </form>
  );
}
