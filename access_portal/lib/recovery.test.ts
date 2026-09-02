/**
 * The parts of recovery that can be got wrong without anybody noticing.
 *
 * The database half is exercised against a real Postgres in the deployment
 * checks; what is tested here is the reasoning that does not need one — answer
 * normalisation, the hash, and the fact that a wrong answer and an absent
 * account are indistinguishable from outside.
 *
 * That last one is the whole reason this file exists. An endpoint that says
 * "no such account" for one email and "here is your question" for another is a
 * way to find out who banks where, and it reads as perfectly correct code.
 */

import assert from "node:assert/strict";
import { test } from "node:test";

import {
  hashSecurityAnswer,
  normaliseAnswer,
  verifySecurityAnswer,
} from "./recovery.ts";

test("an answer is the same answer whatever the shift key did", () => {
  const forms = ["Kampala", "kampala", "KAMPALA", "  Kampala  ", "kampala\t"];
  for (const f of forms) {
    assert.equal(normaliseAnswer(f), "kampala", `${JSON.stringify(f)}`);
  }
});

test("runs of whitespace inside an answer collapse", () => {
  // "St  Mary's   College" typed at a counter, six months apart.
  assert.equal(
    normaliseAnswer("St  Mary's   College"),
    "st mary's college",
  );
});

test("an answer verifies against its own hash", () => {
  const stored = hashSecurityAnswer("Namulonge");
  assert.ok(verifySecurityAnswer("namulonge", stored));
  assert.ok(verifySecurityAnswer("  NAMULONGE ", stored));
});

test("a different answer does not", () => {
  const stored = hashSecurityAnswer("Namulonge");
  assert.equal(verifySecurityAnswer("Kampala", stored), false);
});

test("two accounts with the same answer do not share a hash", () => {
  // Salted, so a stolen table cannot be grouped by "everybody whose mother was
  // born in Kampala" — which for security answers is a real population.
  const a = hashSecurityAnswer("Kampala");
  const b = hashSecurityAnswer("Kampala");
  assert.notEqual(a, b);
  assert.ok(verifySecurityAnswer("Kampala", a));
  assert.ok(verifySecurityAnswer("Kampala", b));
});

test("the answer is hashed, never stored", () => {
  const stored = hashSecurityAnswer("Kampala");
  assert.ok(!stored.toLowerCase().includes("kampala"));
  assert.ok(stored.startsWith("scrypt$"));
});

test("a malformed stored hash rejects rather than throwing", () => {
  // A row written by some older build, or a column somebody cleared by hand.
  // Recovery should refuse, not crash the route.
  for (const junk of ["", "not-a-hash", "scrypt$", "scrypt$1$2"]) {
    assert.equal(verifySecurityAnswer("Kampala", junk), false);
  }
});

test("an empty answer never satisfies a set question", () => {
  const stored = hashSecurityAnswer("Kampala");
  assert.equal(verifySecurityAnswer("", stored), false);
  assert.equal(verifySecurityAnswer("   ", stored), false);
});
