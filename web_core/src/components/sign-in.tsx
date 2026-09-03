"use client";

/**
 * Signing in, and getting back in.
 *
 * The recovery flow is the reason this is one component rather than two: the
 * person who has forgotten their password very often does not remember their
 * username either, and a "forgot password" link that asks for the username
 * first is a door with the key behind it. So recovery starts from the email
 * address — the one identifier nobody forgets — and hands the username back.
 */

import { useState } from "react";

type Mode = "signin" | "ask" | "answer";

async function post(path: string, body: unknown) {
  const res = await fetch(path, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
  const parsed = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  return { ok: res.ok, body: parsed };
}

export function SignIn({
  productName,
  next = "/",
}: {
  productName: string;
  next?: string;
}) {
  const [mode, setMode] = useState<Mode>("signin");
  const [identifier, setIdentifier] = useState("");
  const [password, setPassword] = useState("");
  const [question, setQuestion] = useState("");
  const [answer, setAnswer] = useState("");
  const [newPassword, setNewPassword] = useState("");
  const [error, setError] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError("");
    setNote("");
    try {
      if (mode === "signin") {
        const r = await post("/api/auth/login", { identifier, password });
        if (!r.ok) return setError(String(r.body.error ?? "Sign-in failed."));
        window.location.href = next;
        return;
      }

      if (mode === "ask") {
        const r = await post("/api/auth/recover", { identifier });
        if (!r.ok) return setError(String(r.body.error ?? "Recovery failed."));
        setQuestion(String(r.body.question ?? ""));
        setMode("answer");
        return;
      }

      const r = await post("/api/auth/recover", {
        identifier,
        answer,
        newPassword,
      });
      if (!r.ok) return setError(String(r.body.error ?? "Recovery failed."));
      // The username is the half they came for, so it leads. The second
      // sentence exists because the two credentials really are separate: the
      // portal stores scrypt, the till stores its own sha256, and somebody who
      // resets here and then cannot sign in at the counter would otherwise
      // conclude the reset had failed.
      setNote(
        `Your username is ${r.body.username}. Sign in with your new password.\n\nThis is your portal password — the web, the control app and linking a machine. The login at the counter is a separate password and is changed there.`,
      );
      setMode("signin");
      setPassword("");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div
      className="glass-layout"
      style={{ display: "grid", placeItems: "center", padding: 24 }}
    >
      <form
        className="glass-card"
        onSubmit={submit}
        style={{ width: "min(420px, 100%)" }}
      >
        <h1 style={{ margin: "0 0 4px", fontSize: "1.25rem" }}>
          {productName}
        </h1>
        <p className="glass-card__note" style={{ marginBottom: 20 }}>
          {mode === "signin"
            ? "Sign in to see your records from anywhere."
            : "Answer the question your administrator set."}
        </p>

        <label className="glass-label" htmlFor="identifier">
          {mode === "signin" ? "Username or email" : "Email address"}
        </label>
        <input
          className="glass-input"
          id="identifier"
          value={identifier}
          autoComplete="username"
          onChange={(e) => setIdentifier(e.target.value)}
          required
          disabled={mode === "answer"}
        />

        {mode === "signin" ? (
          <>
            <label
              className="glass-label"
              htmlFor="password"
              style={{ marginTop: 16 }}
            >
              Password
            </label>
            <input
              className="glass-input"
              id="password"
              type="password"
              value={password}
              autoComplete="current-password"
              onChange={(e) => setPassword(e.target.value)}
              required
            />
          </>
        ) : null}

        {mode === "answer" ? (
          <>
            <p
              className="glass-card__title"
              style={{ marginTop: 16, fontSize: "0.9375rem" }}
            >
              {question}
            </p>
            <input
              className="glass-input"
              value={answer}
              aria-label="Your answer"
              onChange={(e) => setAnswer(e.target.value)}
              required
            />
            <label
              className="glass-label"
              htmlFor="newPassword"
              style={{ marginTop: 16 }}
            >
              New password
            </label>
            <input
              className="glass-input"
              id="newPassword"
              type="password"
              value={newPassword}
              autoComplete="new-password"
              minLength={6}
              onChange={(e) => setNewPassword(e.target.value)}
              required
            />
          </>
        ) : null}

        {error ? (
          <p className="glass-error" style={{ marginTop: 16 }} role="alert">
            {error}
          </p>
        ) : null}
        {note ? (
          // `pre-line` because the note is two paragraphs — the username, then
          // which password was actually changed. HTML collapses the newline
          // otherwise and the two run together into one long sentence.
          <p
            className="glass-card__note"
            style={{ marginTop: 16, whiteSpace: "pre-line" }}
            role="status"
          >
            {note}
          </p>
        ) : null}

        <button
          className="glass-button glass-button--primary"
          type="submit"
          disabled={busy}
          style={{ width: "100%", marginTop: 20 }}
        >
          {busy
            ? "Working…"
            : mode === "signin"
              ? "Sign in"
              : mode === "ask"
                ? "Find my question"
                : "Set my new password"}
        </button>

        <p style={{ marginTop: 16, marginBottom: 0, textAlign: "center" }}>
          <button
            type="button"
            className="glass-button"
            style={{ background: "none", border: 0, padding: 0 }}
            onClick={() => {
              setError("");
              setNote("");
              setMode(mode === "signin" ? "ask" : "signin");
            }}
          >
            {mode === "signin"
              ? "I have forgotten my username or password"
              : "Back to sign in"}
          </button>
        </p>
      </form>
    </div>
  );
}
