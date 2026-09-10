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

import { useEffect, useState } from "react";

type Mode = "signin" | "ask" | "answer";

/** How long to wait after the last keystroke before asking whose picture to show. */
const LOOKUP_DEBOUNCE_MS = 500;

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
  const [companyImage, setCompanyImage] = useState<string | null>(null);
  const [companyName, setCompanyName] = useState<string | null>(null);

  // Whose picture to show on the left — asked again, debounced, every time
  // the identifier changes enough to plausibly be a different person. A
  // stale response landing after a newer keystroke is discarded: `current`
  // closes over the identifier this particular call was for.
  useEffect(() => {
    if (mode !== "signin" || identifier.trim().length < 3) {
      setCompanyImage(null);
      setCompanyName(null);
      return;
    }
    let current = true;
    const timer = setTimeout(() => {
      post("/api/auth/branding-lookup", { identifier: identifier.trim() }).then(
        ({ body }) => {
          if (!current) return;
          setCompanyImage(typeof body.loginImage === "string" ? body.loginImage : null);
          setCompanyName(typeof body.companyName === "string" ? body.companyName : null);
        },
      );
    }, LOOKUP_DEBOUNCE_MS);
    return () => {
      current = false;
      clearTimeout(timer);
    };
  }, [identifier, mode]);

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
      style={{
        display: "flex",
        flexWrap: "wrap",
        alignItems: "center",
        justifyContent: "center",
        gap: 32,
        padding: 24,
      }}
    >
      <div
        aria-hidden={!companyImage}
        style={{
          width: "min(420px, 100%)",
          aspectRatio: "4 / 3",
          borderRadius: "var(--glass-radius-large)",
          overflow: "hidden",
          border: "1px solid var(--glass-border)",
          background: "var(--glass-surface-sunken)",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          flexShrink: 0,
        }}
      >
        {companyImage ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={companyImage}
            alt={companyName ? `${companyName}'s sign-in picture` : "Sign-in picture"}
            style={{ width: "100%", height: "100%", objectFit: "cover" }}
          />
        ) : (
          <span
            className="glass-card__note"
            style={{ fontSize: "1.5rem", fontWeight: 600, opacity: 0.5 }}
          >
            {productName}
          </span>
        )}
      </div>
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
