/**
 * Cookie shape for the browser session. Kept in one place so every route that
 * sets or clears it agrees on the flags.
 */
export function sessionCookie(name: string, value: string) {
  return {
    name,
    value,
    httpOnly: true,
    secure: process.env.NODE_ENV === "production",
    sameSite: "lax" as const,
    path: "/",
    maxAge: 7 * 24 * 60 * 60,
  };
}

/** Same cookie, expired — used by sign-out. */
export function clearedSessionCookie(name: string) {
  return { ...sessionCookie(name, ""), maxAge: 0 };
}
