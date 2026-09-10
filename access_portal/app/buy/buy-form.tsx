"use client";

import Link from "next/link";
import { useState } from "react";

import { PRODUCTS, PRODUCT_LABELS } from "@/lib/products";

interface Issued {
  reference: string;
  licenseKey: string;
}

export default function BuyForm() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [issued, setIssued] = useState<Issued | null>(null);
  const [copied, setCopied] = useState(false);

  async function onSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    const form = new FormData(event.currentTarget);
    try {
      const res = await fetch("/api/checkout", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          product: form.get("product"),
          companyName: form.get("companyName"),
          email: form.get("email"),
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(data.error ?? "Could not issue a license.");
        setBusy(false);
        return;
      }
      // A hosted gateway answers with somewhere to go, not with a key: the key
      // is cut when its confirmation lands.
      if (data.redirectUrl) {
        window.location.href = data.redirectUrl;
        return;
      }
      setIssued({ reference: data.reference, licenseKey: data.licenseKey });
      setBusy(false);
    } catch {
      setError("Could not reach the portal. Check your connection.");
      setBusy(false);
    }
  }

  if (issued) {
    return (
      <div className="panel">
        <h2 style={{ marginTop: 0 }}>Your license key</h2>
        <p className="mono" style={{ fontSize: "1.4rem", letterSpacing: "0.04em" }}>
          {issued.licenseKey}
        </p>
        <p className="muted">
          Order <span className="mono">{issued.reference}</span>. Write both
          down — the key works once, and it creates your workspace.
        </p>
        <div className="btn-row">
          <Link href={`/signup?key=${encodeURIComponent(issued.licenseKey)}`}>
            <button type="button">Create your account</button>
          </Link>
          <button
            type="button"
            className="secondary"
            onClick={() => {
              navigator.clipboard?.writeText(issued.licenseKey);
              setCopied(true);
            }}
          >
            {copied ? "Copied" : "Copy key"}
          </button>
        </div>
      </div>
    );
  }

  return (
    <form className="panel" onSubmit={onSubmit}>
      <label className="field">
        <span>Which system</span>
        <select name="product" required defaultValue="">
          <option value="" disabled>
            Choose your system…
          </option>
          {PRODUCTS.map((p) => (
            <option key={p} value={p}>
              {PRODUCT_LABELS[p] ?? p}
            </option>
          ))}
        </select>
        <small>The one your counter machine already runs.</small>
      </label>
      <label className="field">
        <span>Company name</span>
        <input name="companyName" autoComplete="organization" required />
      </label>
      <label className="field">
        <span>E-mail</span>
        <input name="email" type="email" autoComplete="email" required />
        <small>Where your key and receipt go.</small>
      </label>

      {error && <p className="notice notice--error">{error}</p>}

      <div className="btn-row">
        <button type="submit" disabled={busy}>
          {busy ? "Issuing your license…" : "Get my license"}
        </button>
      </div>
    </form>
  );
}
