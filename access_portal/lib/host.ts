import type { NextRequest } from "next/server";

import { slugify } from "./slug.ts";

/**
 * Which company a request is addressed to, read off the Host header.
 *
 * The decided shape is **one portal behind a wildcard record**:
 * `acme.portal.theye.7void.uk` and `beta.portal.theye.7void.uk` are the same
 * deployment, and the leftmost label says which company database to open. A
 * company that later buys its own domain is a CNAME and a row, not a redeploy.
 *
 * Until now the company was chosen by session alone and there was no
 * Host-header handling anywhere in the portal, so the subdomain was decorative:
 * a token minted for one company worked identically on every other company's
 * address. It does not any more — see `hostCompanyMismatch`.
 *
 * The host is attacker-controlled in the sense that anyone can send any Host
 * header, so it is only ever used to **narrow** what a caller may reach, never
 * to widen it. The authority stays the signed token.
 */

/**
 * Hostnames that are the portal itself rather than a company.
 *
 * `PORTAL_APEX_HOSTS` overrides this at deploy time, comma-separated, for a
 * staging domain or a renamed apex.
 */
function apexHosts(): Set<string> {
  const configured = (process.env.PORTAL_APEX_HOSTS || "")
    .split(",")
    .map((h) => h.trim().toLowerCase())
    .filter(Boolean);
  return new Set(
    configured.length > 0
      ? configured
      : [
          "7void.uk",
          "www.7void.uk",
          // The storefront — where the installers and the product pages are.
          // It **must** be listed: `companySlugFromHost` takes the leftmost
          // label, so without this a visitor to theye.7void.uk is read as a
          // company called "theye" and every token is judged against it.
          "theye.7void.uk",
          "www.theye.7void.uk",
          // The signup and admin front door, which is a portal address rather
          // than any one company's. Companies sit one label to its left.
          "portal.theye.7void.uk",
          "localhost",
          "127.0.0.1",
        ],
  );
}

/** Strip the port, lower-case, and drop a trailing dot. */
export function normaliseHost(raw: string | null | undefined): string {
  return String(raw ?? "")
    .split(",")[0]
    .trim()
    .toLowerCase()
    .replace(/\.$/, "")
    .replace(/:\d+$/, "");
}

/**
 * The company slug a host names, or `null` when the host is the portal itself.
 *
 * Returns `null` rather than throwing for anything unrecognised: an unknown
 * host is not a company, and treating it as one would let a made-up Host header
 * decide which database to open.
 */
export function companySlugFromHost(
  rawHost: string | null | undefined,
): string | null {
  const host = normaliseHost(rawHost);
  if (!host) return null;
  if (apexHosts().has(host)) return null;

  // Vercel preview deployments and any other *.vercel.app are the portal, not
  // a company — otherwise every preview URL would look like a tenant.
  if (host.endsWith(".vercel.app")) return null;

  const labels = host.split(".");
  // A bare hostname with no dots (a container name, a LAN address) is not a
  // subdomain of anything.
  if (labels.length < 3) return null;

  const slug = slugify(labels[0]);
  return slug.length >= 2 ? slug : null;
}

/**
 * True when the request is addressed to one company and the caller belongs to
 * another.
 *
 * This is the whole point of the subdomain: without it a token is a key to its
 * own company's data from *any* address, and `acme.7void.uk` is a label rather
 * than a boundary. With it, a leaked token still only works where it belongs,
 * which is one more place an accident has to get past.
 *
 * A request to the apex is not a mismatch — that is the front door, where a
 * caller signs in before anyone knows which company they are.
 */
export function hostCompanyMismatch(
  req: NextRequest,
  companySlug: string | null | undefined,
): boolean {
  const wanted = companySlugFromHost(req.headers.get("host"));
  if (wanted === null) return false;
  if (!companySlug) return false;
  return wanted !== companySlug;
}
