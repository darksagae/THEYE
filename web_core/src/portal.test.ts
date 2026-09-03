import { test, describe, afterEach } from "node:test";
import assert from "node:assert/strict";

import { portalOrigin, portalFetch, PortalError } from "./portal.ts";
import {
  belongsToProduct,
  readClaims,
  sessionFrom,
  webSessionCookie,
  clearedWebSessionCookie,
} from "./session.ts";
import { visibleSections, type NavSection } from "./nav.ts";

/** A token as `signToken` makes one: base64url payload, dot, signature. */
function token(payload: Record<string, unknown>): string {
  const body = Buffer.from(JSON.stringify(payload)).toString("base64url");
  return `${body}.not-checked-here`;
}

const FUTURE = Math.floor(Date.now() / 1000) + 3600;
const PAST = Math.floor(Date.now() / 1000) - 60;

const GRACE = {
  sub: "grace",
  aid: 4,
  cid: 2,
  company: "Acme Pharmacy",
  slug: "acme",
  db: "client_acme",
  role: "dispenser",
  product: "pharma_pos",
  iat: 1,
  exp: FUTURE,
};

describe("which address the portal is asked at", () => {
  const saved = process.env.PORTAL_ORIGIN;
  afterEach(() => {
    if (saved === undefined) delete process.env.PORTAL_ORIGIN;
    else process.env.PORTAL_ORIGIN = saved;
  });

  test("a company is asked at its own subdomain", () => {
    // This is what keeps `hostCompanyMismatch` alive. Calling the apex would
    // switch that check off — the portal reads the front door as "not a
    // company" — and the subdomain would go back to being a label.
    process.env.PORTAL_ORIGIN = "https://portal.theye.7void.uk";
    assert.equal(portalOrigin("acme"), "https://acme.portal.theye.7void.uk");
  });

  test("no company means the front door", () => {
    process.env.PORTAL_ORIGIN = "https://portal.theye.7void.uk";
    assert.equal(portalOrigin(null), "https://portal.theye.7void.uk");
  });

  test("localhost and previews are left alone", () => {
    // Prefixing these names a host that does not resolve, and the whole web
    // fails to load locally for a reason nothing explains.
    process.env.PORTAL_ORIGIN = "http://localhost:3000";
    assert.equal(portalOrigin("acme"), "http://localhost:3000");
    process.env.PORTAL_ORIGIN = "https://portal-abc.vercel.app";
    assert.equal(portalOrigin("acme"), "https://portal-abc.vercel.app");
  });
});

describe("a call to the portal", () => {
  const realFetch = globalThis.fetch;
  afterEach(() => {
    globalThis.fetch = realFetch;
  });

  test("carries the token as a bearer, never as a cookie", async () => {
    // The portal's cookie is SameSite=Lax and would not survive the trip. A
    // bearer is what `currentClaims` reads first, and it is the whole reason
    // this shape needed no portal change.
    let seen: RequestInit | undefined;
    globalThis.fetch = (async (_url: string, init: RequestInit) => {
      seen = init;
      return { ok: true, json: async () => ({ salesToday: 1 }) };
    }) as never;

    await portalFetch("/api/control/summary", { token: "tok", slug: "acme" });
    const headers = seen!.headers as Record<string, string>;
    assert.equal(headers.authorization, "Bearer tok");
    assert.equal(seen!.cache, "no-store");
  });

  test("the portal's own words reach the person", async () => {
    // "That needs a manager's account" is worth reading. Replacing it with
    // "Error 403" makes somebody ask an administrator what they did wrong.
    globalThis.fetch = (async () => ({
      ok: false,
      status: 403,
      json: async () => ({ error: "That needs a manager's account" }),
    })) as never;

    await assert.rejects(
      portalFetch("/api/control/books", { token: "t", slug: "acme" }),
      (e: PortalError) =>
        e.status === 403 && e.message === "That needs a manager's account",
    );
  });

  test("a gateway page instead of JSON still refuses cleanly", async () => {
    globalThis.fetch = (async () => ({
      ok: false,
      status: 502,
      json: async () => {
        throw new Error("not JSON");
      },
    })) as never;

    await assert.rejects(
      portalFetch("/api/control/summary", { token: "t", slug: "acme" }),
      (e: PortalError) => e.status === 502,
    );
  });
});

describe("the web's own cookie", () => {
  test("script on the page cannot read the token", () => {
    // It is a bearer credential for the company's whole database. Nothing on
    // the page needs it, and an XSS that could read it would be a key rather
    // than a nuisance.
    const c = webSessionCookie("tok");
    assert.equal(c.httpOnly, true);
    assert.equal(c.sameSite, "lax");
    assert.equal(c.path, "/");
  });

  test("signing out expires it rather than blanking it", () => {
    const c = clearedWebSessionCookie();
    assert.equal(c.maxAge, 0);
    assert.equal(c.value, "");
  });
});

describe("reading the token", () => {
  test("it says who is signed in", () => {
    const claims = readClaims(token(GRACE))!;
    assert.equal(claims.username, "grace");
    assert.equal(claims.slug, "acme");
    assert.equal(claims.role, "dispenser");
    assert.equal(claims.product, "pharma_pos");
  });

  test("nonsense reads as signed out rather than throwing", () => {
    // A cookie from an older shape, or a truncated one. A page that throws
    // here is a page nobody can sign in at to fix it.
    for (const bad of ["", "...", "not-base64.sig", undefined, null]) {
      assert.equal(readClaims(bad as string), null);
    }
  });

  test("a payload missing what it must have is refused", () => {
    assert.equal(readClaims(token({ company: "Acme" })), null);
  });

  test("an expired token is no session", () => {
    // Passing it on to fail at the portal shows an error about a session
    // nobody can see. The sign-in form is what this person needs.
    assert.equal(sessionFrom(token({ ...GRACE, exp: PAST })), null);
    assert.ok(sessionFrom(token(GRACE)));
  });

  test("a live token carries its company into the session", () => {
    const s = sessionFrom(token(GRACE))!;
    assert.equal(s.slug, "acme");
    assert.equal(s.claims.company, "Acme Pharmacy");
  });
});

describe("the wrong door", () => {
  test("a school's account is refused at the pharmacy's web", () => {
    // Letting it through shows this person their own company's records
    // through the wrong product's screens, and every page is empty for a
    // reason nothing on the page explains.
    const school = readClaims(token({ ...GRACE, product: "school_manager" }))!;
    assert.equal(belongsToProduct(school, "pharma_pos"), false);
  });

  test("the right product is let through", () => {
    assert.equal(belongsToProduct(readClaims(token(GRACE))!, "pharma_pos"), true);
  });

  test("a token minted before the check existed still works", () => {
    // Refusing it would lock people out for the length of a token's life over
    // a label that was not there when they signed in.
    const old = readClaims(token({ ...GRACE, product: undefined }))!;
    assert.equal(old.product, undefined);
    assert.equal(belongsToProduct(old, "pharma_pos"), true);
  });
});

describe("the sidebar shows what opens", () => {
  const SECTIONS: NavSection[] = [
    {
      items: [
        { href: "/", label: "Dashboard", resource: "summary" },
        { href: "/sales", label: "Sales Ledger", resource: "sales" },
      ],
    },
    {
      heading: "Manager",
      items: [
        { href: "/books", label: "Books", resource: "books" },
        { href: "/audit", label: "Audit", resource: "audit" },
      ],
    },
    { items: [{ href: "/settings", label: "Settings" }] },
  ];

  test("a product's own narrowing hides what the portal still serves", () => {
    // The pharmacy hides inventory from a dispenser; a produce yard shows it.
    // That rule cannot live in the portal without taking the stock list away
    // from the clerk who needs it, so it lives beside the layout.
    const withGate: NavSection[] = [
      {
        items: [
          { href: "/", label: "Dashboard", resource: "summary" },
          { href: "/inventory", label: "Inventory", resource: "inventory", managerOnly: true },
        ],
      },
    ];
    const all = ["summary", "inventory"];
    assert.deepEqual(
      visibleSections(withGate, all, "dispenser").flatMap((s) => s.items.map((i) => i.label)),
      ["Dashboard"],
    );
    assert.deepEqual(
      visibleSections(withGate, all, "manager").flatMap((s) => s.items.map((i) => i.label)),
      ["Dashboard", "Inventory"],
    );
  });

  test("no role given hides nothing, so a caller that forgets it fails open in the sidebar only", () => {
    // The portal still refuses. A sidebar that silently emptied itself because
    // a page forgot to pass the role would look like a broken deploy.
    const withGate: NavSection[] = [
      { items: [{ href: "/x", label: "X", managerOnly: true }] },
    ];
    assert.equal(visibleSections(withGate, null).length, 1);
  });

  test("a dispenser is not offered the books", () => {
    // The portal already filtered `resources` by role. Offering a door that
    // answers 403 is worse than not offering it.
    const visible = visibleSections(SECTIONS, ["summary", "sales"]);
    const labels = visible.flatMap((s) => s.items.map((i) => i.label));
    assert.deepEqual(labels, ["Dashboard", "Sales Ledger", "Settings"]);
  });

  test("a section left with nothing in it disappears", () => {
    // Otherwise a dispenser sees a "Manager" heading with a blank space under
    // it, which reads as a page that failed to load.
    const visible = visibleSections(SECTIONS, ["summary", "sales"]);
    assert.ok(!visible.some((s) => s.heading === "Manager"));
  });

  test("a screen that reads nothing is always shown", () => {
    const visible = visibleSections(SECTIONS, []);
    assert.deepEqual(
      visible.flatMap((s) => s.items.map((i) => i.label)),
      ["Settings"],
    );
  });

  test("before the catalogue arrives, nothing is hidden", () => {
    // Hiding on null would blank the sidebar for a moment on every load, and
    // the tabs would appear to flicker in.
    assert.deepEqual(visibleSections(SECTIONS, null), SECTIONS);
  });
});
