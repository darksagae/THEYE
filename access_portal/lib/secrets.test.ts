import { test, describe, before } from "node:test";
import assert from "node:assert/strict";

process.env.PORTAL_SECRET ??= "a-test-secret-that-is-long-enough";

const { seal, open, isSealed } = await import("./secrets.ts");

describe("sealing a company's connection string", () => {
  const url = "postgresql://acme_role:hunter2@ep-x.neon.tech/client_acme";

  test("what goes in comes back out", () => {
    assert.equal(open(seal(url)), url);
  });

  test("the plaintext is not in the sealed value", () => {
    // The whole point. A dump of theye_control must not be a list of working
    // logins to every client's books.
    const sealed = seal(url);
    assert.ok(!sealed.includes("hunter2"));
    assert.ok(!sealed.includes("client_acme"));
    assert.ok(!sealed.includes("neon.tech"));
  });

  test("sealing twice gives different ciphertext", () => {
    // A fresh IV each time, so two companies with the same password do not
    // produce the same sealed value and give that away.
    assert.notEqual(seal(url), seal(url));
  });

  test("a tampered value is refused, not silently mangled", () => {
    // GCM authenticates. Without the tag check a flipped bit would decrypt to
    // a different connection string, which is a worse failure than an error.
    const sealed = seal(url);
    const parts = sealed.split(".");
    const body = Buffer.from(parts[3], "base64url");
    body[0] ^= 0xff;
    parts[3] = body.toString("base64url");
    assert.throws(() => open(parts.join(".")));
  });

  test("a value from an older shape is recognised as unsealed", () => {
    // Existing rows hold a plain database name from before per-company Neon.
    // Telling them apart is what lets the migration be gradual.
    assert.equal(isSealed("client_acme"), false);
    assert.equal(isSealed(seal(url)), true);
    assert.equal(isSealed(null), false);
  });

  test("nonsense is refused rather than half-read", () => {
    assert.throws(() => open("v1.only.two"));
    assert.throws(() => open("not-sealed-at-all"));
  });
});
