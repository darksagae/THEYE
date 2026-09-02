import { cookies } from "next/headers";

import { SESSION_COOKIE, type Claims, verifyToken } from "./auth.ts";

/**
 * The signed-in person, for server components. Route handlers use
 * [currentClaims] instead — they have the request in hand.
 */
export async function currentSession(): Promise<Claims | null> {
  const jar = await cookies();
  return verifyToken(jar.get(SESSION_COOKIE)?.value);
}
