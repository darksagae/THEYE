/**
 * What every page in every product web does before it can show anything.
 *
 * Three steps, in one place because getting any of them wrong is invisible:
 * find the session or send the person to sign in, ask the portal for the
 * resource catalogue so the sidebar offers only doors that open, and turn a
 * refusal into something a person can read rather than a stack trace.
 *
 * It lives here rather than in each product because it was identical in the
 * first two and would have been identical in the other nine. A product calls
 * `makePage` once with its name and its nav, and gets back the `Page` its
 * screens wrap themselves in.
 */

import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import type { ReactNode } from "react";

import { availableResources, PortalError, type PortalSession } from "../portal.ts";
import { WEB_SESSION_COOKIE, sessionFrom } from "../session.ts";
import { visibleSections, type NavSection } from "../nav.ts";
import { GlassShell, LoadFailure } from "./shell.tsx";

export interface ProductConfig {
  /** The product directory name, e.g. "pharma_pos". */
  product: string;
  /** What the sidebar calls it. */
  productName: string;
  nav: NavSection[];
}

export interface Signed extends PortalSession {
  username: string;
  company: string;
  role: string;
}

export function makePage(config: ProductConfig) {
  /**
   * The signed-in session, or a redirect to sign in.
   *
   * `?next=` carries where they were going, so somebody who followed a link to
   * the books lands on the books after signing in rather than on the dashboard
   * wondering where the link went.
   */
  async function requireSession(path: string): Promise<Signed> {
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
  async function Page<T>({
    path,
    load,
    children,
    after,
  }: {
    path: string;
    load: (session: PortalSession) => Promise<T>;
    /**
     * The page body.
     *
     * The signed-in person arrives as a second argument because some pages
     * need to know who is looking, not just what was loaded — a settings page
     * shows a manager the form for setting somebody else's recovery question
     * and shows everybody else only their own.
     */
    children: (data: T, who: Signed) => ReactNode;
    /**
     * Content shown after the body regardless of whether `load` succeeded.
     *
     * `RecoverySetup` and `BrandingSetup` belong here, not in `children`: both
     * write straight to the portal's own tables (a security question, a
     * sign-in picture) and never touch whatever `load` fetched. Nesting them
     * inside `children` ties two unrelated things together — a company whose
     * till has never synced a branch, or whose `load` call is failing for any
     * other reason, would lose the ability to set a recovery question at
     * exactly the moment a manager most needs to reach for one.
     */
    after?: (who: Signed) => ReactNode;
  }) {
    const session = await requireSession(path);

    // The catalogue is asked for separately and allowed to fail: a sidebar
    // that shows everything is a smaller problem than a page that will not
    // render because the menu could not be built.
    let resources: string[] | null = null;
    try {
      resources = await availableResources(session);
    } catch {
      resources = null;
    }

    let body: ReactNode;
    try {
      body = children(await load(session), session);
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
        productName={config.productName}
        companyName={session.company}
        username={session.username}
        sections={visibleSections(config.nav, resources, session.role)}
        currentPath={path}
      >
        {body}
        {after ? after(session) : null}
      </GlassShell>
    );
  }

  return { Page, requireSession };
}
