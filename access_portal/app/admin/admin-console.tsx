"use client";

import { useState } from "react";

import { PRODUCTS, PRODUCT_LABELS } from "@/lib/products";

interface Key {
  key: string;
  product: string;
  issued_to?: string | null;
  claimed_at?: string | null;
  expires_at?: string | null;
}

/**
 * The secret is held in React state for as long as the tab is open, and
 * nowhere else — no cookie, no localStorage, no query string.
 *
 * That is a deliberate trade. Re-typing it after a refresh is a small cost;
 * a credential that opens every company's control plane sitting in browser
 * storage, on a machine that also browses the web, is not.
 */
export default function AdminConsole() {
  const [secret, setSecret] = useState("");
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [note, setNote] = useState<string | null>(null);
  const [issued, setIssued] = useState<string[]>([]);
  const [keys, setKeys] = useState<Key[] | null>(null);

  async function call(path: string, init: RequestInit = {}) {
    const res = await fetch(path, {
      ...init,
      headers: {
        ...(init.headers ?? {}),
        Authorization: `Bearer ${secret}`,
      },
    });
    const data = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    if (!res.ok) {
      // 401 has one cause worth naming, because it is the one people hit.
      throw new Error(
        res.status === 401
          ? "That secret does not match ADMIN_SECRET on this deployment. " +
            "Note it is only set on Production — a preview will always refuse."
          : String(data.error ?? `The portal returned ${res.status}`),
      );
    }
    return data;
  }

  function guard(): boolean {
    setError(null);
    setNote(null);
    if (!secret.trim()) {
      setError("Paste the admin secret first.");
      return false;
    }
    return true;
  }

  async function migrate() {
    if (!guard()) return;
    setBusy("migrate");
    try {
      const out = await call("/api/admin/migrate", { method: "POST" });
      setNote(
        `Control database ready (${out.migrated}). Safe to press again after ` +
          `any deploy — it only creates what is missing.`,
      );
    } catch (e) {
      setError(e instanceof Error ? e.message : "The migration failed.");
    } finally {
      setBusy(null);
    }
  }

  async function issue(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!guard()) return;
    const form = new FormData(event.currentTarget);
    setBusy("keys");
    setIssued([]);
    try {
      const out = await call("/api/admin/keys", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          product: form.get("product"),
          issuedTo: form.get("issuedTo"),
          count: Number(form.get("count") || 1),
          expiresAt: form.get("expiresAt") || undefined,
        }),
      });
      setIssued((out.keys as string[]) ?? []);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not issue the keys.");
    } finally {
      setBusy(null);
    }
  }

  async function listKeys() {
    if (!guard()) return;
    setBusy("list");
    try {
      const out = await call("/api/admin/keys");
      setKeys((out.keys as Key[]) ?? []);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not read the keys.");
    } finally {
      setBusy(null);
    }
  }

  return (
    <>
      <div className="panel">
        <label className="field">
          <span>Admin secret</span>
          <input
            type="password"
            value={secret}
            onChange={(e) => setSecret(e.target.value)}
            placeholder="ADMIN_SECRET"
            autoComplete="off"
            spellCheck={false}
          />
          <small>
            Kept in this tab only — never saved, and gone when you close it.
          </small>
        </label>
      </div>

      {error ? <p className="notice notice--error">{error}</p> : null}
      {note ? <p className="notice">{note}</p> : null}

      <h2>1. Set the portal up</h2>
      <div className="panel">
        <p className="muted">
          Creates the <code className="mono">theye_control</code> database, its
          tables, and revokes public access to it. Run once after the first
          deploy — and again after any deploy that changes the schema.
        </p>
        <div className="btn-row">
          <button type="button" onClick={migrate} disabled={busy !== null}>
            {busy === "migrate" ? "Creating…" : "Create the control database"}
          </button>
        </div>
      </div>

      <h2>2. Issue a licence key</h2>
      <form className="panel" onSubmit={issue}>
        <p className="muted">
          A buyer types this into sign-up. It carries the product, so the
          portal knows which system that company runs.
        </p>
        <label className="field">
          <span>Product</span>
          <select name="product" defaultValue={PRODUCTS[0]}>
            {PRODUCTS.map((p) => (
              <option key={p} value={p}>
                {PRODUCT_LABELS[p] ?? p}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          <span>Issued to</span>
          <input name="issuedTo" placeholder="Acme Pharmacy, Kampala" />
          <small>For your records. The buyer never sees it.</small>
        </label>
        <label className="field">
          <span>How many</span>
          <input name="count" type="number" min={1} max={50} defaultValue={1} />
        </label>
        <label className="field">
          <span>Expires (optional)</span>
          <input name="expiresAt" type="date" />
          <small>Leave empty for a key that does not expire.</small>
        </label>
        <div className="btn-row">
          <button type="submit" disabled={busy !== null}>
            {busy === "keys" ? "Issuing…" : "Issue"}
          </button>
        </div>

        {issued.length > 0 ? (
          <>
            <p className="muted" style={{ marginTop: 16 }}>
              Send these to the buyer. They are shown once here, but you can
              always look them up below.
            </p>
            <ul className="rows">
              {issued.map((k) => (
                <li key={k}>
                  {/* Large and monospaced: these get read out over a phone. */}
                  <span className="mono" style={{ fontSize: "1.05rem" }}>
                    {k}
                  </span>
                  <button
                    type="button"
                    onClick={() => navigator.clipboard?.writeText(k)}
                  >
                    Copy
                  </button>
                </li>
              ))}
            </ul>
          </>
        ) : null}
      </form>

      <h2>3. Keys already issued</h2>
      <div className="panel">
        <p className="muted">
          For when somebody rings up having lost theirs.
        </p>
        <div className="btn-row">
          <button type="button" onClick={listKeys} disabled={busy !== null}>
            {busy === "list" ? "Loading…" : "Show issued keys"}
          </button>
        </div>
        {keys !== null ? (
          keys.length === 0 ? (
            <p className="muted" style={{ marginTop: 12 }}>
              No keys issued yet.
            </p>
          ) : (
            <ul className="rows" style={{ marginTop: 12 }}>
              {keys.map((k) => (
                <li key={k.key}>
                  <span className="mono">{k.key}</span>
                  <span className="muted">
                    {PRODUCT_LABELS[k.product] ?? k.product}
                    {k.issued_to ? ` · ${k.issued_to}` : ""}
                    {k.claimed_at ? " · claimed" : " · unused"}
                  </span>
                </li>
              ))}
            </ul>
          )
        ) : null}
      </div>
    </>
  );
}
