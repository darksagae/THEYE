import assert from "node:assert/strict";
import { test } from "node:test";

import { cleanFeatures } from "./features.ts";

/**
 * The coercion both feature routes share. Everything here is a way the map
 * could quietly re-enable something the owner switched off.
 */

test("real booleans pass through", () => {
  assert.deepEqual(cleanFeatures({ reports: false, expenses: true }), {
    reports: false,
    expenses: true,
  });
});

test('the string "false" is false, not truthy', () => {
  // The one that matters. A switch stored or posted as a string would
  // otherwise read as on at the counter, which is the exact opposite of what
  // the owner asked for.
  assert.deepEqual(cleanFeatures({ reports: "false" }), { reports: false });
});

test('the string "true" is true, because that is what a form posts', () => {
  assert.deepEqual(cleanFeatures({ reports: "true" }), { reports: true });
});

test("anything else is false rather than a guess", () => {
  assert.deepEqual(cleanFeatures({ a: 1, b: null, c: "yes", d: {} }), {
    a: false,
    b: false,
    c: false,
    d: false,
  });
});

test("nothing at all is an empty map, not an error", () => {
  // A company that has never set a switch is not a special case: the till
  // reads an empty map as "nothing restricted".
  assert.deepEqual(cleanFeatures(null), {});
  assert.deepEqual(cleanFeatures(undefined), {});
  assert.deepEqual(cleanFeatures("nonsense"), {});
  assert.deepEqual(cleanFeatures([1, 2]), {});
});

test("a name that is not an identifier is dropped", () => {
  // Keeps the map to things a product could actually be asking about, rather
  // than whatever a caller felt like posting.
  assert.deepEqual(
    cleanFeatures({ "drop table": true, "Reports": true, ok_one: true }),
    { ok_one: true },
  );
});
