"use client";

import { useState } from "react";

/**
 * A secret held back until asked for. The connection string grants full access
 * to the company's data, so it stays masked by default — someone reading the
 * dashboard over a shoulder or on a shared screen shouldn't catch it.
 */
export default function Reveal({ value }: { value: string }) {
  const [shown, setShown] = useState(false);
  const [copied, setCopied] = useState(false);

  async function copy() {
    try {
      await navigator.clipboard.writeText(value);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      setShown(true); // No clipboard permission — let them select it by hand.
    }
  }

  return (
    <div>
      <div className="scroll-x">
        <p
          className="mono"
          style={{
            marginTop: 14,
            padding: "10px 12px",
            border: "1px solid var(--border)",
            borderRadius: 9,
            fontSize: 13,
            whiteSpace: shown ? "pre-wrap" : "nowrap",
            wordBreak: shown ? "break-all" : "normal",
            color: shown ? "var(--ink)" : "var(--muted)",
          }}
        >
          {shown ? value : "•".repeat(48)}
        </p>
      </div>
      <div className="btn-row" style={{ marginTop: 12 }}>
        <button
          type="button"
          className="secondary"
          onClick={() => setShown((s) => !s)}
        >
          {shown ? "Hide" : "Reveal"}
        </button>
        <button type="button" className="secondary" onClick={copy}>
          {copied ? "Copied" : "Copy"}
        </button>
      </div>
    </div>
  );
}
