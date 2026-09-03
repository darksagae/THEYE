/**
 * Getting back in when both the username and the password are gone.
 *
 * That is the case that actually happens. Somebody who works a counter signs in
 * once a day at a machine that remembers them, and six months later they are at
 * a different branch with no idea what they typed the first time. nsb's flow
 * starts from the username, which is the half they are least likely to have.
 *
 * So the account is found by **email**, which is the one identifier nobody
 * forgets and which `accounts` already carries, unique and case-insensitive.
 * Answering the question correctly returns the username *and* sets a new
 * password — no weaker than the reset itself, and it is the half they came for.
 *
 * Where an administrator fits: they set the question in the first place, and
 * they can always reset a password outright from the control app. This is the
 * path that does not need them to be awake.
 */

import { controlDb } from "./db.ts";
import { hashPassword, verifyPassword } from "./auth.ts";
import { audit, findAccountByIdentifier } from "./accounts.ts";

/** Five wrong answers, then a quarter of an hour. */
const MAX_ATTEMPTS = 5;
const LOCKOUT_MINUTES = 15;

/**
 * One message for "no such account", "no question set" and "not active".
 *
 * Distinguishing them would turn this endpoint into a way to ask which email
 * addresses have accounts. The person who genuinely owns the address is told
 * the same thing and goes to their administrator, which is where the answer is.
 */
const NOT_AVAILABLE =
  "Security question recovery is not set up for that account. " +
  "Ask your administrator to reset your password.";

const LOCKED =
  "Too many incorrect answers. Wait a few minutes, or ask your " +
  "administrator to reset your password.";

/**
 * "Kampala", "kampala " and "KAMPALA" are the same answer.
 *
 * Somebody typing their mother's maiden name into a phone six months later
 * should not be defeated by a capital letter.
 */
export function normaliseAnswer(answer: string): string {
  return answer.trim().toLowerCase().replace(/\s+/g, " ");
}

/**
 * Hashed like a password, because it is one — and often a worse one, being
 * guessable by anybody who knows the person. Salted scrypt, so two accounts
 * with the same answer do not share a hash.
 */
export function hashSecurityAnswer(answer: string): string {
  return hashPassword(normaliseAnswer(answer));
}

export function verifySecurityAnswer(answer: string, stored: string): boolean {
  return verifyPassword(normaliseAnswer(answer), stored);
}

interface RecoveryRow {
  id: number;
  username: string;
  status: string;
  security_question: string | null;
  security_answer_hash: string | null;
  security_failed_attempts: number;
  security_locked_until: string | null;
}

async function recoveryFor(identifier: string): Promise<RecoveryRow | null> {
  const account = await findAccountByIdentifier(identifier);
  if (!account) return null;
  const rows = (await controlDb()`
    SELECT id, username, status, security_question, security_answer_hash,
           security_failed_attempts, security_locked_until
    FROM accounts WHERE id = ${account.id} LIMIT 1
  `) as RecoveryRow[];
  return rows[0] ?? null;
}

function isLocked(row: RecoveryRow): boolean {
  if (!row.security_locked_until) return false;
  return new Date(row.security_locked_until).getTime() > Date.now();
}

function usable(row: RecoveryRow | null): row is RecoveryRow {
  return (
    row !== null &&
    row.status === "active" &&
    !!row.security_question &&
    !!row.security_answer_hash
  );
}

/** The question to put to somebody who has lost their way in. */
export async function questionFor(
  identifier: string,
): Promise<{ ok: true; question: string } | { ok: false; error: string }> {
  const row = await recoveryFor(identifier);
  if (!usable(row)) return { ok: false, error: NOT_AVAILABLE };
  if (isLocked(row)) return { ok: false, error: LOCKED };
  return { ok: true, question: row.security_question! };
}

/**
 * Checks the answer and, if it is right, sets a new password and hands back the
 * username.
 *
 * ## What this resets, and what it does not
 *
 * The **portal** account: the web, the control app, and binding a machine.
 * Not the counter login, which is a separate credential in the till's own
 * `staff` table.
 *
 * This used to queue a `sync_users` command carrying the new hash, on the
 * reasoning that a password changed only in the cloud leaves somebody locked
 * out at the counter they are standing at. The reasoning was right and the
 * command could never have worked: the portal stores `scrypt$N$salt$key` and
 * every till stores `sha256("<product>::<password>")`. Writing one into the
 * other's column would have left the person unable to sign in at the counter
 * *and* told them the reset had succeeded — worse than not sending it, because
 * it looks like it worked.
 *
 * Nothing consumed the command either; it sat in the queue undelivered from
 * the day it was written. Until the two credentials are one thing, a counter
 * password is changed at the counter, and the caller says so.
 */
export async function answerAndReset(
  identifier: string,
  answer: string,
  newPassword: string,
): Promise<
  | { ok: true; username: string }
  | { ok: false; error: string; attemptsRemaining?: number }
> {
  if (newPassword.length < 6) {
    return { ok: false, error: "Choose a password of at least 6 characters" };
  }

  const row = await recoveryFor(identifier);
  if (!usable(row)) return { ok: false, error: NOT_AVAILABLE };
  if (isLocked(row)) return { ok: false, error: LOCKED };

  if (!verifySecurityAnswer(answer, row.security_answer_hash!)) {
    const attempts = row.security_failed_attempts + 1;
    const lock = attempts >= MAX_ATTEMPTS;
    await controlDb()`
      UPDATE accounts
         SET security_failed_attempts = ${lock ? 0 : attempts},
             security_locked_until = ${
               lock
                 ? new Date(Date.now() + LOCKOUT_MINUTES * 60_000).toISOString()
                 : null
             }
       WHERE id = ${row.id}
    `;
    if (lock) {
      await audit(row.username, "recovery_locked", "too many wrong answers");
      return { ok: false, error: LOCKED };
    }
    return {
      ok: false,
      error: "That answer does not match what is on file.",
      attemptsRemaining: MAX_ATTEMPTS - attempts,
    };
  }

  const account = await findAccountByIdentifier(identifier);
  if (!account) return { ok: false, error: NOT_AVAILABLE };

  const hash = hashPassword(newPassword);
  await controlDb()`
    UPDATE accounts
       SET password_hash = ${hash},
           security_failed_attempts = 0,
           security_locked_until = NULL
     WHERE id = ${row.id}
  `;

  await audit(row.username, "recovery_reset", account.company.name);
  return { ok: true, username: row.username };
}

/**
 * Sets or replaces an account's question. The administrator's half.
 *
 * Passing an empty answer clears recovery for the account, which is how an
 * administrator takes it away from somebody who should not have it.
 */
export async function setSecurityQuestion(
  accountId: number,
  question: string,
  answer: string,
): Promise<void> {
  const q = question.trim();
  const a = answer.trim();
  if (!q || !a) {
    await controlDb()`
      UPDATE accounts
         SET security_question = NULL, security_answer_hash = NULL,
             security_failed_attempts = 0, security_locked_until = NULL
       WHERE id = ${accountId}
    `;
    return;
  }
  await controlDb()`
    UPDATE accounts
       SET security_question = ${q},
           security_answer_hash = ${hashSecurityAnswer(a)},
           security_failed_attempts = 0,
           security_locked_until = NULL
     WHERE id = ${accountId}
  `;
}
