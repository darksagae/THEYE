/**
 * The chrome around every product web: a sidebar, a header, and the page.
 *
 * It takes its nav as data rather than knowing any product's screens, because
 * thirteen products have thirteen different sidebars and one of them is a
 * school. What it does know is the shape they share — the classes `glass.css`
 * defines, and the rule that a tab nobody may open is not shown.
 */

import type { ReactNode } from "react";

import type { NavSection } from "../nav.ts";

export function GlassShell({
  productName,
  companyName,
  username,
  sections,
  currentPath,
  banner,
  children,
}: {
  productName: string;
  companyName: string;
  username: string;
  sections: NavSection[];
  currentPath: string;
  /** A guest banner, or anything else that must sit above the page. */
  banner?: ReactNode;
  children: ReactNode;
}) {
  return (
    <div className="glass-layout">
      <div className="glass-shell">
        <nav className="glass-sidebar" aria-label="Sections">
          <p className="glass-kpi-card__label" style={{ marginBottom: 4 }}>
            {productName}
          </p>
          <p
            className="glass-card__title"
            style={{ fontSize: "1.0625rem", marginBottom: 20 }}
          >
            {companyName}
          </p>

          {sections.map((section, i) => (
            <div key={section.heading ?? i} style={{ marginBottom: 16 }}>
              {section.heading ? (
                <p
                  className="glass-kpi-card__label"
                  style={{ marginBottom: 6, paddingLeft: 16 }}
                >
                  {section.heading}
                </p>
              ) : null}
              {section.items.map((item) => (
                <a
                  key={item.href}
                  href={item.href}
                  className="glass-nav-item"
                  // Exact match, not startsWith: "/sales" must not light up
                  // while you are on "/sales-returns".
                  aria-current={item.href === currentPath ? "page" : undefined}
                >
                  {item.label}
                </a>
              ))}
            </div>
          ))}
        </nav>

        <main className="glass-main">
          <header
            style={{
              display: "flex",
              justifyContent: "space-between",
              alignItems: "baseline",
              gap: 16,
              marginBottom: 24,
            }}
          >
            <p className="glass-card__note" style={{ margin: 0 }}>
              Signed in as <strong>{username}</strong>
            </p>
            <form method="post" action="/api/auth/logout">
              <button className="glass-button" type="submit">
                Sign out
              </button>
            </form>
          </header>
          {banner}
          {children}
        </main>
      </div>
    </div>
  );
}

/** A page's title and its one-line explanation of itself. */
export function PageHeading({
  title,
  note,
}: {
  title: string;
  note?: string;
}) {
  return (
    <div style={{ marginBottom: 24 }}>
      <h1 style={{ margin: 0, fontSize: "1.5rem", letterSpacing: "-0.02em" }}>
        {title}
      </h1>
      {note ? (
        <p className="glass-card__note" style={{ marginTop: 6 }}>
          {note}
        </p>
      ) : null}
    </div>
  );
}

/**
 * What a page shows when the portal said no.
 *
 * Distinct from an empty table on purpose: "nobody has sold anything yet" and
 * "we could not ask" look identical as a blank page, and only one of them is
 * something the person can do anything about.
 */
export function LoadFailure({ message }: { message: string }) {
  return (
    <section className="glass-card">
      <h2 className="glass-card__title">This did not load</h2>
      <p className="glass-error" style={{ marginTop: 8 }}>
        {message}
      </p>
      <p className="glass-card__note" style={{ marginTop: 8 }}>
        Your records are safe on the counter machine — this is the web copy.
      </p>
    </section>
  );
}
