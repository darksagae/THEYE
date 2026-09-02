import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));

/**
 * The bug this file exists for: `setSecurityQuestion` was written, tested and
 * called from nowhere. Every unit test passed. The feature did not exist —
 * every person clicking "I have forgotten my password" was told recovery was
 * not set up, correctly, because nothing could set it up.
 *
 * Unit tests cannot catch that. These check the wiring, not the logic.
 */
describe("recovery is reachable, not just written", () => {
  const route = `${root}app/api/auth/security-question/route.ts`;

  test("there is a route that sets a question", () => {
    assert.ok(existsSync(route), "no /api/auth/security-question route");
    const s = readFileSync(route, "utf8");
    assert.match(s, /setSecurityQuestion/);
    assert.match(s, /export async function POST/);
  });

  test("a manager can set somebody else's, and only in their own company", () => {
    // Without the company check a manager at one company could set the
    // recovery question on an account at another, then use it to get in.
    const s = readFileSync(route, "utf8");
    assert.match(s, /company_id !== claims\.cid/);
  });

  test("setting your own asks for your current password", () => {
    // A recovery question is a way back into the account. Somebody who sat
    // down at an unlocked machine must not be able to replace it quietly.
    const s = readFileSync(route, "utf8");
    assert.match(s, /verifyPassword\(password/);
  });

  test("something in the estate actually calls the route", () => {
    // The whole point. A route nothing calls is the same dead end one step
    // further along.
    const setup = `${root}../web_core/src/components/recovery-setup.tsx`;
    assert.ok(existsSync(setup), "nothing offers a form for it");
    assert.match(
      readFileSync(setup, "utf8"),
      /"\/api\/auth\/security-question"/,
    );
  });

  test("every product's settings page offers it", () => {
    const products = [
      "agri_pos", "campus_manager", "car_sales_system", "membership_manager",
      "pharma_pos", "produce_system", "property_manager", "restaurant_manager",
      "school_manager", "secondary_manager", "social_manager", "supermarket_pos",
    ];
    for (const p of products) {
      const page = `${root}../${p}/web_app/app/settings/page.tsx`;
      assert.ok(existsSync(page), `${p} has no settings page`);
      assert.match(
        readFileSync(page, "utf8"),
        /RecoverySetup/,
        `${p} does not offer recovery setup`,
      );
    }
  });
});
