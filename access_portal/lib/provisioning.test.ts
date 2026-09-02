import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const accounts = readFileSync(`${root}lib/accounts.ts`, "utf8");
const db = readFileSync(`${root}lib/db.ts`, "utf8");
const neon = readFileSync(`${root}lib/neon.ts`, "utf8");

/**
 * How a new customer's database comes into being.
 *
 * These read the source, because the thing worth protecting is a decision
 * rather than a return value: which shape a company gets, and what happens
 * when the configuration is half-right.
 */
describe("provisioning a hybrid customer", () => {
  test("a configured key gives the company its own Neon project", () => {
    assert.match(accounts, /if \(neonConfigured\(\)\)/);
    assert.match(accounts, /createCompanyProject\(slug\)/);
  });

  test("no key falls back to the shared project, so development works", () => {
    // Every company created before per-company Neon lives this way, and a
    // developer has no Neon account. A hard requirement here would make the
    // portal unrunnable locally.
    assert.match(accounts, /provisionCompanyDatabase\(dbName\)/);
  });

  test("a wrong key fails the signup rather than falling back", () => {
    // Quietly putting a paying customer into the shared project is the
    // mistake nobody notices until they ask for their data back. neonFetch
    // throws on a bad response and signup does not catch it.
    assert.match(neon, /throw new NeonError\(message\)/);
    const block = accounts.slice(accounts.indexOf("if (neonConfigured())"));
    const branch = block.slice(0, block.indexOf("} else {"));
    assert.ok(!/catch/.test(branch), "signup must not swallow a Neon failure");
  });

  test("the connection string is sealed before it is stored", () => {
    // It is a live credential. A dump of theye_control must not be a list of
    // working logins to every client's books.
    assert.match(accounts, /sealedUrl = seal\(project\.connectionUri\)/);
    assert.ok(
      !/database_url_sealed.*connectionUri/s.test(
        accounts.slice(accounts.indexOf("INSERT INTO companies")),
      ),
      "the raw URI must never reach the INSERT",
    );
  });

  test("reads find a company by id, not by database name", () => {
    // A name cannot say which Neon project it is in. Asking by id is what
    // lets one portal serve both shapes at once.
    assert.match(db, /export async function companyDbFor\(companyId: number\)/);
    assert.match(db, /isSealed\(row\.database_url_sealed\)/);
  });

  test("the pooled connection string is preferred", () => {
    // The portal runs as serverless functions that come and go. A direct
    // connection string exhausts Postgres' connection limit under exactly the
    // load a busy shop produces.
    assert.match(neon, /pooler_host/);
  });

  test("nothing deletes a Neon project on a failed signup", () => {
    // An empty project costs pennies. A cleanup path that deletes the wrong
    // one costs a customer their books, so there is deliberately no automatic
    // caller of deleteCompanyProject.
    assert.ok(!/deleteCompanyProject/.test(accounts));
  });
});
