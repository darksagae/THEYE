/**
 * What every page in this web does before it can show anything.
 *
 * Three steps, in one place because getting any of them wrong is invisible:
 * find the session or send the person to sign in, ask the portal for the
 * resource catalogue so the sidebar offers only doors that open, and turn a
 * refusal into something a person can read rather than a stack trace.
 */

import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import type { ReactNode } from "react";

import {
  GlassShell,
  LoadFailure,
  PortalError,
  WEB_SESSION_COOKIE,
  availableResources,
  sessionFrom,
  visibleSections,
  type PortalSession,
} from "@theye/web-core";

import { NAV, PRODUCT_NAME } from "./product.ts";

/**
 * The signed-in session, or a redirect to sign in.
 *
 * `?next=` carries where they were going, so somebody who followed a link to
 * the books lands on the books after signing in rather than on the dashboard
 * wondering where the link went.
 */
export async function requireSession(
  path: string,
): Promise<
  PortalSession & { username: string; company: string; role: string }
> {
  const jar = await cookies();
  const session = sessionFrom(jar.get(WEB_SESSION_COOKIE)?.value);
  if (!session) {
    redirect(`/sign-in?next=${encodeURIComponent(path)}`);
  }
  return {
    token: session.token,
    slug: session.slug,
    username: session.claims.username,
    company: session.claims.company,
    role: session.claims.role,
  };
}

/**
 * Render a page inside the shell.
 *
 * `load` runs against the portal; if it refuses, the shell still draws — the
 * person keeps their sidebar and can go somewhere that works, instead of
 * meeting a bare error page and having to retype the address.
 */
export async function Page<T>({
  path,
  load,
  children,
}: {
  path: string;
  load: (session: PortalSession) => Promise<T>;
  children: (data: T) => ReactNode;
}) {
  const session = await requireSession(path);

  // The catalogue is asked for separately and allowed to fail: a sidebar that
  // shows everything is a smaller problem than a page that will not render
  // because the menu could not be built.
  let resources: string[] | null = null;
  try {
    resources = await availableResources(session);
  } catch {
    resources = null;
  }

  let body: ReactNode;
  try {
    body = children(await load(session));
  } catch (e) {
    body = (
      <LoadFailure
        message={
          e instanceof PortalError
            ? e.message
            : "The portal could not be reached. Try again in a moment."
        }
      />
    );
  }

  return (
    <GlassShell
      productName={PRODUCT_NAME}
      companyName={session.company}
      username={session.username}
      sections={visibleSections(NAV, resources, session.role)}
      currentPath={path}
    >
      {body}
    </GlassShell>
  );
}
