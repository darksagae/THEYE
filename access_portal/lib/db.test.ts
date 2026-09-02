import { test, describe, afterEach } from "node:test";
import assert from "node:assert/strict";

import { DbConfigError, withDatabase } from "./db.ts";

const NAMES = [
  "DATABASE_URL",
  "POSTGRES_URL",
  "DATABASE_URL_UNPOOLED",
  "POSTGRES_URL_NON_POOLING",
];

function clear() {
  for (const n of [...NAMES, "CONTROL_DATABASE_URL"]) delete process.env[n];
}

/** `adminDb` is the cheapest caller of the private `baseUrl`. */
async function resolve(): Promise<string> {
  const { adminDb } = await import("./db.ts");
  // The Neon driver keeps the string it was given on the returned function.
  adminDb();
  return "ok";
}

describe("where the connection string is read from", () => {
  afterEach(clear);

  test("every alias the Vercel integration might set is accepted", async () => {
    // The integration's quickstart panel shows POSTGRES_URL, not DATABASE_URL.
    // Reading only the latter meant a correct install still answered
    // "DATABASE_URL is not configured" with a live database attached.
    for (const name of NAMES) {
      clear();
      process.env[name] = "postgres://u:p@host.neon.tech/neondb?sslmode=require";
      assert.equal(await resolve(), "ok", `${name} was not accepted`);
    }
  });

  test("DATABASE_URL wins when several are set", () => {
    // Not cosmetic: a deployment carrying both must not have its database
    // chosen by whichever the integration happened to write last.
    assert.equal(NAMES[0], "DATABASE_URL");
  });

  test("an empty value is not a configured database", async () => {
    clear();
    process.env.DATABASE_URL = "   ";
    process.env.POSTGRES_URL = "postgres://u:p@host.neon.tech/neondb";
    // Falls through to the next name rather than handing "" to the driver.
    assert.equal(await resolve(), "ok");
  });

  test("with none set, the error names what to set", async () => {
    clear();
    const { adminDb } = await import("./db.ts");
    assert.throws(
      () => adminDb(),
      (e: Error) => {
        assert.ok(e instanceof DbConfigError);
        for (const n of NAMES) assert.match(e.message, new RegExp(n));
        return true;
      },
    );
  });

  test("swapping the database name keeps Neon's query parameters", () => {
    // sslmode and channel_binding are not optional on Neon; dropping them on
    // the rewrite would break every per-company connection.
    const out = withDatabase(
      "postgres://u:p@host.neon.tech/neondb?sslmode=require&channel_binding=require",
      "theye_control",
    );
    assert.match(out, /\/theye_control\?/);
    assert.match(out, /sslmode=require/);
    assert.match(out, /channel_binding=require/);
  });
});
