"use client";

/**
 * The picture shown on this company's own sign-in page.
 *
 * Reads back through the same client-side `<img>` shape it saves in: pick a
 * file, the browser turns it into a `data:` URI, that string is both the
 * preview here and what `/sign-in` puts in an `<img src>` for anybody typing
 * this company's username. No crop tool, no upload progress bar — one file,
 * downsized in the browser so the request stays small, saved on submit.
 */

import { useEffect, useRef, useState } from "react";

/** Long enough to hold most photos comfortably; short enough to stay a fast page. */
const MAX_DIMENSION = 640;
const JPEG_QUALITY = 0.82;

/** Shrink and re-encode a picked file into a modest data: URI. */
function resize(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(new Error("Could not read that file."));
    reader.onload = () => {
      const img = new Image();
      img.onerror = () => reject(new Error("That does not look like an image."));
      img.onload = () => {
        const scale = Math.min(1, MAX_DIMENSION / Math.max(img.width, img.height));
        const w = Math.max(1, Math.round(img.width * scale));
        const h = Math.max(1, Math.round(img.height * scale));
        const canvas = document.createElement("canvas");
        canvas.width = w;
        canvas.height = h;
        const ctx = canvas.getContext("2d");
        if (!ctx) return reject(new Error("This browser cannot resize images."));
        ctx.drawImage(img, 0, 0, w, h);
        resolve(canvas.toDataURL("image/jpeg", JPEG_QUALITY));
      };
      img.src = String(reader.result);
    };
    reader.readAsDataURL(file);
  });
}

export function BrandingSetup({ role }: { role: string }) {
  const manager = role === "manager" || role === "owner" || role === "admin";
  const [current, setCurrent] = useState<string | null>(null);
  const [preview, setPreview] = useState<string | null>(null);
  const [note, setNote] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const fileInput = useRef<HTMLInputElement>(null);

  useEffect(() => {
    fetch("/api/auth/branding")
      .then((r) => (r.ok ? r.json() : null))
      .then((d) => d && setCurrent(d.loginImage ?? null))
      .catch(() => {
        // Not knowing what is set is a smaller problem than a page that will
        // not render, so the form still works.
      });
  }, []);

  if (!manager) return null;

  async function pick(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file) return;
    setError("");
    setNote("");
    try {
      setPreview(await resize(file));
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not read that file.");
    }
  }

  async function save(loginImage: string | null) {
    setBusy(true);
    setError("");
    setNote("");
    try {
      const res = await fetch("/api/auth/branding", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ loginImage }),
      });
      const parsed = (await res.json().catch(() => ({}))) as Record<string, unknown>;
      if (!res.ok) {
        setError(String(parsed.error ?? "That did not save."));
        return;
      }
      setCurrent(loginImage);
      setPreview(null);
      setNote(loginImage ? "Saved. Your sign-in page now shows it." : "Removed.");
    } finally {
      setBusy(false);
    }
  }

  const shown = preview ?? current;

  return (
    <div className="glass-card">
      <h2 className="glass-card__title">Your sign-in picture</h2>
      <p className="glass-card__note">
        Shown beside the form on your own sign-in page, once somebody has
        typed a username or email there recognised as yours. Nobody else's
        sign-in page changes.
      </p>

      <div style={{ display: "flex", gap: 20, alignItems: "flex-start", marginTop: 16 }}>
        <div
          style={{
            width: 160,
            height: 100,
            borderRadius: "var(--glass-radius-medium)",
            border: "1px solid var(--glass-border)",
            background: "var(--glass-surface-sunken)",
            overflow: "hidden",
            flexShrink: 0,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          {shown ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img
              src={shown}
              alt="Your sign-in picture"
              style={{ width: "100%", height: "100%", objectFit: "cover" }}
            />
          ) : (
            <span className="glass-card__note" style={{ fontSize: 12 }}>
              No picture set
            </span>
          )}
        </div>

        <div style={{ display: "flex", flexDirection: "column", gap: 10 }}>
          <input
            ref={fileInput}
            type="file"
            accept="image/*"
            onChange={pick}
            style={{ display: "none" }}
          />
          <button
            type="button"
            className="glass-button"
            onClick={() => fileInput.current?.click()}
            disabled={busy}
          >
            Choose a picture
          </button>
          {preview ? (
            <button
              type="button"
              className="glass-button glass-button--primary"
              onClick={() => save(preview)}
              disabled={busy}
            >
              {busy ? "Saving…" : "Save this picture"}
            </button>
          ) : null}
          {current ? (
            <button
              type="button"
              className="glass-button"
              onClick={() => save(null)}
              disabled={busy}
            >
              Remove picture
            </button>
          ) : null}
        </div>
      </div>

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
    </div>
  );
}
