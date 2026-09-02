/**
 * Sealing the credentials the control database has to hold.
 *
 * Giving every company its own Neon project means the portal must store a
 * connection string per company — and a connection string is a live
 * credential, not a name. A dump of `theye_control` would otherwise be a list
 * of working logins to every client's books.
 *
 * So they are sealed with AES-256-GCM under a key derived from
 * `PORTAL_SECRET`, which lives in the deployment environment and never in the
 * database. Somebody who gets the database gets ciphertext; they need the
 * running environment as well.
 *
 * This is not a substitute for keeping the database private. It removes one
 * step from "the dump leaked" to "every client's data is readable", which is
 * the step that matters when the first thing happens at three in the morning.
 */

import crypto from "node:crypto";

const ALGORITHM = "aes-256-gcm";

/**
 * The same secret the session tokens are signed with, stretched into a key.
 *
 * Stretched rather than used raw: `PORTAL_SECRET` is a signing secret of
 * unknown length, and AES needs exactly 32 bytes. The salt is fixed and public
 * — it exists to separate this key from the signing use of the same secret, so
 * neither can be used to attack the other, not to slow an attacker down.
 */
function key(): Buffer {
  const secret = process.env.PORTAL_SECRET;
  if (!secret) {
    throw new Error(
      "PORTAL_SECRET is not configured — company credentials cannot be sealed",
    );
  }
  return crypto.hkdfSync(
    "sha256",
    Buffer.from(secret, "utf8"),
    Buffer.from("theye:company-credentials", "utf8"),
    Buffer.alloc(0),
    32,
  ) as unknown as Buffer;
}

/**
 * `v1.<iv>.<tag>.<ciphertext>`, all base64url.
 *
 * The version prefix is there so a future key rotation can tell sealed values
 * apart rather than failing to decrypt and looking like corruption.
 */
export function seal(plaintext: string): string {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv(ALGORITHM, key(), iv);
  const enc = Buffer.concat([
    cipher.update(plaintext, "utf8"),
    cipher.final(),
  ]);
  return [
    "v1",
    iv.toString("base64url"),
    cipher.getAuthTag().toString("base64url"),
    enc.toString("base64url"),
  ].join(".");
}

/**
 * Opens a sealed value, or throws.
 *
 * Throws rather than returning null on purpose: every caller needs the
 * credential to do its job, and a null would turn a key mismatch into a
 * confusing "no database" error three frames away from the cause.
 */
export function open(sealed: string): string {
  const [version, iv, tag, body] = sealed.split(".");
  if (version !== "v1" || !iv || !tag || !body) {
    throw new Error("That credential is not in a shape this portal can open");
  }
  const decipher = crypto.createDecipheriv(
    ALGORITHM,
    key(),
    Buffer.from(iv, "base64url"),
  );
  decipher.setAuthTag(Buffer.from(tag, "base64url"));
  return (
    decipher.update(Buffer.from(body, "base64url")).toString("utf8") +
    decipher.final("utf8")
  );
}

/** Whether a stored value looks sealed, for telling old rows from new. */
export function isSealed(value: string | null | undefined): boolean {
  return typeof value === "string" && value.startsWith("v1.");
}
