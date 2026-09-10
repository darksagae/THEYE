"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export default function SignupForm({ initialKey = "" }: { initialKey?: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function onSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    const form = new FormData(event.currentTarget);
    try {
      const res = await fetch("/api/auth/signup", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          licenseKey: form.get("licenseKey"),
          companyName: form.get("companyName"),
          email: form.get("email"),
          username: form.get("username"),
          password: form.get("password"),
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(data.error ?? "Could not create the account.");
        setBusy(false);
        return;
      }
      router.replace("/dashboard");
      router.refresh();
    } catch {
      setError("Could not reach the portal. Check your connection.");
      setBusy(false);
    }
  }

  return (
    <form className="panel" onSubmit={onSubmit}>
      <label className="field">
        <span>License key</span>
        <input
          name="licenseKey"
          placeholder="THEYE-XXXXX-XXXXX-XXXXX"
          autoCapitalize="characters"
          spellCheck={false}
          className="mono"
          defaultValue={initialKey}
          required
        />
        <small>
          {initialKey
            ? "Carried over from your purchase."
            : "Issued with your purchase."}
        </small>
      </label>
      <label className="field">
        <span>Company name</span>
        <input name="companyName" autoComplete="organization" required />
        <small>As it should appear on the control centre.</small>
      </label>
      <label className="field">
        <span>E-mail</span>
        <input name="email" type="email" autoComplete="email" required />
      </label>
      <label className="field">
        <span>Manager username</span>
        <input
          name="username"
          autoComplete="username"
          autoCapitalize="none"
          spellCheck={false}
          required
        />
        <small>What you&apos;ll type into the control app.</small>
      </label>
      <label className="field">
        <span>Password</span>
        <input
          name="password"
          type="password"
          autoComplete="new-password"
          minLength={10}
          required
        />
        <small>At least 10 characters. This guards your company&apos;s books.</small>
      </label>

      {error && <p className="notice notice--error">{error}</p>}

      <div className="btn-row">
        <button type="submit" disabled={busy}>
          {busy ? "Creating your workspace…" : "Create account"}
        </button>
      </div>
    </form>
  );
}
