import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, existsSync, readFileSync } from "node:fs";

import { PRODUCTS, PRODUCT_LABELS } from "./accounts.ts";

/**
 * That the portal can sell what has been built.
 *
 * `PRODUCTS` gates `/api/admin/keys`, and a key is the only way into signup.
 * A product missing from it has a finished web, a finished control app and a
 * working sync, and no route to a customer — which is the state seven of the
 * twelve were in.
 */

/** Every product directory carrying a `web_app`, which is what has a cloud half. */
const BUILT = readdirSync("..", { withFileTypes: true })
  .filter((e) => e.isDirectory() && existsSync(`../${e.name}/web_app/lib/product.ts`))
  .map((e) => e.name)
  .sort();

describe("what can be sold matches what was built", () => {
  test("there are twelve products with a web", () => {
    assert.equal(BUILT.length, 12, BUILT.join(", "));
  });

  test("every built product can have a licence key issued", () => {
    for (const product of BUILT) {
      assert.ok(
        (PRODUCTS as readonly string[]).includes(product),
        `${product} has a web but no key can be issued for it, so it cannot ` +
          `be sold`,
      );
    }
  });

  test("the portal invents no product that does not exist", () => {
    for (const product of PRODUCTS) {
      assert.ok(
        BUILT.includes(product),
        `${product} can be sold but has no web_app — a key issued for it ` +
          `would sign somebody in to nothing`,
      );
    }
  });

  test("each name matches what that product's web calls itself", () => {
    // The name travels: key -> companies.product -> the token's `product`
    // claim -> `belongsToProduct(claims, PRODUCT)` in the web. A spelling that
    // differs by one character locks the customer out of their own site with
    // "That account belongs to a different THEYE product".
    for (const product of BUILT) {
      const src = readFileSync(`../${product}/web_app/lib/product.ts`, "utf8");
      const declared = /export const PRODUCT = "([^"]+)"/.exec(src)?.[1];
      assert.equal(
        declared,
        product,
        `${product}/web_app calls itself ${declared}`,
      );
      assert.ok((PRODUCTS as readonly string[]).includes(declared!));
    }
  });

  test("every sellable product has a readable name", () => {
    // Without one the dashboard falls back to the raw slug and greets somebody
    // with "school_manager".
    for (const product of PRODUCTS) {
      assert.ok(PRODUCT_LABELS[product], `${product} has no label`);
      assert.ok(!PRODUCT_LABELS[product].includes("_"), product);
    }
  });
});
