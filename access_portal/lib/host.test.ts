import assert from "node:assert/strict";
import { test } from "node:test";

import { companySlugFromHost, normaliseHost } from "./host.ts";

/**
 * The subdomain is now a boundary rather than a label, so what counts as a
 * company name matters. Run with:
 *
 *     npm test        (from access_portal/)
 *
 * Node's own test runner, strip-types, no dependencies — the portal has three
 * production dependencies and this is not worth a fourth.
 */

test("a company subdomain names its company", () => {
  assert.equal(companySlugFromHost("acme.7void.uk"), "acme");
  assert.equal(companySlugFromHost("kampala-agri.7void.uk"), "kampala-agri");
});

test("the portal's own addresses name nobody", () => {
  // The front door. Signing in here has to work before anyone knows which
  // company the caller belongs to.
  for (const host of [
    "7void.uk",
    "www.7void.uk",
    // The storefront. Absent from this list it reads as a company named
    // "theye", and every request to the download site would be judged against
    // a tenant that does not exist.
    "theye.7void.uk",
    "www.theye.7void.uk",
    "portal.theye.7void.uk",
    "localhost",
    "localhost:3000",
    "127.0.0.1",
  ]) {
    assert.equal(companySlugFromHost(host), null, host);
  }
});

test("a preview deployment is the portal, not a tenant", () => {
  // Otherwise every Vercel preview URL would look like a company called
  // something-git-branch.
  assert.equal(
    companySlugFromHost("theye-portal-git-main-acme.vercel.app"),
    null,
  );
});

test("a bare hostname is not a subdomain of anything", () => {
  assert.equal(companySlugFromHost("portal"), null);
  assert.equal(companySlugFromHost("some-container"), null);
});

test("nothing at all is nobody", () => {
  assert.equal(companySlugFromHost(null), null);
  assert.equal(companySlugFromHost(undefined), null);
  assert.equal(companySlugFromHost(""), null);
  assert.equal(companySlugFromHost("   "), null);
});

test("a one-letter subdomain is not a company", () => {
  // Slugs are at least two characters, so a stray `a.7void.uk` cannot be made
  // to look like one.
  assert.equal(companySlugFromHost("a.7void.uk"), null);
});

test("the host is normalised before anything is decided", () => {
  assert.equal(normaliseHost("ACME.7Void.UK:443"), "acme.7void.uk");
  assert.equal(normaliseHost("acme.7void.uk."), "acme.7void.uk");
  // A proxy that appends rather than replaces leaves a list; the first entry
  // is the one the client asked for.
  assert.equal(normaliseHost("acme.7void.uk, proxy.internal"), "acme.7void.uk");
});

test("a host that is only punctuation cannot become a slug", () => {
  assert.equal(companySlugFromHost("--.7void.uk"), null);
});

test("a company's own bought domain names it too", () => {
  // The whole point of the wildcard shape: a company that buys
  // `portal.acme.co.ug` is a CNAME and a row, and the first label still says
  // which company it is.
  assert.equal(companySlugFromHost("portal.acme.co.ug"), "portal");
});

test("a company sits one label left of the portal, not of the apex", () => {
  // The portal lives at portal.theye.7void.uk, so a company is
  // acme.portal.theye.7void.uk. The leftmost label is still the slug — the
  // depth of the name below it does not change what is read.
  assert.equal(
    companySlugFromHost("acme.portal.theye.7void.uk"),
    "acme",
  );
  assert.equal(
    companySlugFromHost("kampala-agri.portal.theye.7void.uk"),
    "kampala-agri",
  );
});

test("neither the storefront nor the portal front door is a company", () => {
  // Both are three or four labels deep, so the length check alone does not
  // save them — they have to be named.
  assert.equal(companySlugFromHost("theye.7void.uk"), null);
  assert.equal(companySlugFromHost("www.theye.7void.uk"), null);
  assert.equal(companySlugFromHost("portal.theye.7void.uk"), null);
});
