"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export default function LoginForm() {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function onSubmit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    const form = new FormData(event.currentTarget);
    try {
      const res = await fetch("/api/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          identifier: form.get("identifier"),
          password: form.get("password"),
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        setError(data.error ?? "Could not sign in.");
        setBusy(false);
        return;
      }
      // Server component reads the fresh cookie, so refresh rather than push.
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
        <span>Username or e-mail</span>
        <input
          name="identifier"
          autoComplete="username"
          autoCapitalize="none"
          required
        />
      </label>
      <label className="field">
        <span>Password</span>
        <input
          name="password"
          type="password"
          autoComplete="current-password"
          required
        />
      </label>

      {error && <p className="notice notice--error">{error}</p>}

      <div className="btn-row">
        <button type="submit" disabled={busy}>
          {busy ? "Signing in…" : "Sign in"}
        </button>
      </div>
    </form>
  );
}
