"use client";

/**
 * Setting the question that gets you back in.
 *
 * This is the half that was missing. `recovery.ts` and `/api/auth/recover`
 * were written and tested, and the sign-in card offered "I have forgotten my
 * username or password" — but nothing could ever set a question, so the
 * portal's honest answer to everybody was "recovery is not set up for that
 * account". A feature nobody can turn on is a feature nobody has.
 */

import { useEffect, useState } from "react";

/**
 * Suggested questions, and why these ones.
 *
 * Each has a single, stable, written-down answer that does not change and is
 * not on anybody's social media. "Your favourite colour" fails the first test,
 * "your first school" often fails the second, and a mother's maiden name is
 * public record in most of the world.
 *
 * The list is a suggestion, never a limit: somebody who wants their own
 * question types it, and for a lot of people that is the safer choice.
 */
const SUGGESTED = [
  "What was the name of the first village or town you lived in?",
  "What is the registration number of the first vehicle you owned?",
  "Who was your closest childhood friend?",
  "What was the name of your first employer?",
];

export function RecoverySetup({ role }: { role: string }) {
  const manager = role === "manager" || role === "owner" || role === "admin";
  const [question, setQuestion] = useState("");
  const [answer, setAnswer] = useState("");
  const [password, setPassword] = useState("");
  const [forUser, setForUser] = useState("");
  const [current, setCurrent] = useState<string | null>(null);
  const [note, setNote] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    fetch("/api/auth/security-question")
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => d && setCurrent(d.question ?? null))
      .catch(() => {
        // Not knowing whether one is set is a smaller problem than a page
        // that will not render, so the form still works.
      });
  }, []);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError("");
    setNote("");
    try {
      const body = forUser
        ? { username: forUser, question, answer }
        : { question, answer, password };
      const res = await fetch("/api/auth/security-question", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(body),
      });
      const parsed = (await res.json().catch(() => ({}))) as Record<string, unknown>;
      if (!res.ok) {
        setError(String(parsed.error ?? "That did not save."));
        return;
      }
      setNote(
        forUser
          ? `Saved for ${parsed.username}. Tell them the question, not the answer.`
          : "Saved. You can get back in with this if you forget your password.",
      );
      if (!forUser) setCurrent(question);
      setAnswer("");
      setPassword("");
    } finally {
      setBusy(false);
    }
  }

  return (
    <form className="glass-card" onSubmit={submit}>
      <h2 className="glass-card__title">Getting back in</h2>
      <p className="glass-card__note">
        {current
          ? `Your question is set: “${current}”. Setting a new one replaces it.`
          : "You have no question set, so the “forgotten my password” link " +
            "cannot help you yet. Set one now and it will."}
      </p>

      {manager ? (
        <>
          <label className="glass-label" htmlFor="forUser" style={{ marginTop: 16 }}>
            Whose question? Leave empty for your own
          </label>
          <input
            className="glass-input"
            id="forUser"
            value={forUser}
            placeholder="Their username or email"
            onChange={(e) => setForUser(e.target.value)}
          />
        </>
      ) : null}

      <label className="glass-label" htmlFor="question" style={{ marginTop: 16 }}>
        Question
      </label>
      <input
        className="glass-input"
        id="question"
        list="suggested-questions"
        value={question}
        placeholder="Pick one, or write your own"
        onChange={(e) => setQuestion(e.target.value)}
        required
      />
      <datalist id="suggested-questions">
        {SUGGESTED.map((q) => (
          <option key={q} value={q} />
        ))}
      </datalist>

      <label className="glass-label" htmlFor="answer" style={{ marginTop: 16 }}>
        Answer
      </label>
      <input
        className="glass-input"
        id="answer"
        value={answer}
        onChange={(e) => setAnswer(e.target.value)}
        required
      />
      <p className="glass-card__note" style={{ marginTop: 6 }}>
        Capitals and extra spaces do not matter — “Kampala” and “ kampala ”
        are the same answer.
      </p>

      {!forUser ? (
        <>
          <label className="glass-label" htmlFor="current-pw" style={{ marginTop: 16 }}>
            Your current password
          </label>
          <input
            className="glass-input"
            id="current-pw"
            type="password"
            autoComplete="current-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            required
          />
          <p className="glass-card__note" style={{ marginTop: 6 }}>
            {/* Asked for even though you are signed in: a recovery question is
                a way back into the account, and somebody who sat down at an
                unlocked machine must not be able to replace it quietly. */}
            Asked because this is a way back into your account — not because we
            have forgotten who you are.
          </p>
        </>
      ) : null}

      {error ? (
        <p className="glass-error" style={{ marginTop: 16 }} role="alert">
          {error}
        </p>
      ) : null}
      {note ? (
        <p className="glass-card__note" style={{ marginTop: 16 }} role="status">
          {note}
        </p>
      ) : null}

      <button
        className="glass-button glass-button--primary"
        type="submit"
        disabled={busy}
        style={{ marginTop: 20 }}
      >
        {busy ? "Saving…" : current && !forUser ? "Replace my question" : "Save"}
      </button>
    </form>
  );
}
