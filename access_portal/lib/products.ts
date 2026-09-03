/**
 * The product catalogue: pure data, and deliberately in a file of its own.
 *
 * It used to live in `accounts.ts`, which reaches Neon and `node:crypto`. The
 * moment a client component imported the list to build a dropdown, the whole
 * server module was pulled into the browser bundle and the build failed with
 * `Reading from "node:crypto" is not handled`. `tsc` passes that happily —
 * only `next build` catches it.
 *
 * So: no imports here, ever. Both a server route and a `"use client"` form can
 * read it.
 */
/**
 * The products a license key can be issued against.
 *
 * **This is the list of what can be sold.** `/api/admin/keys` refuses any
 * product not named here, and without a key nobody can sign up — so a product
 * missing from this array has a finished web, a finished control app and a
 * working sync, and no way to reach a customer.
 *
 * It held five for a long time while twelve had webs. The seven schools,
 * property, membership, restaurant and social products were built and could
 * not be sold.
 *
 * **`car_sales_system`, not `car_sales`.** The name travels: the licence key's
 * product becomes `companies.product`, which becomes the token's `product`
 * claim, which `belongsToProduct` compares against the web's own
 * `PRODUCT` — and `car_sales_system/web_app` calls itself
 * `car_sales_system`. Under the old spelling that comparison was false and the
 * car sales web answered "That account belongs to a different THEYE product"
 * to the person the key was issued to. Renamed before the first key exists, so
 * there is nothing to migrate.
 *
 * `movie_box` is absent on purpose: no cloud replica, so nothing to sell a
 * portal account for.
 */
export const PRODUCTS = [
  "agri_pos",
  "pharma_pos",
  "supermarket_pos",
  "produce_system",
  "car_sales_system",
  "school_manager",
  "secondary_manager",
  "campus_manager",
  "property_manager",
  "membership_manager",
  "restaurant_manager",
  "social_manager",
] as const;

export type Product = (typeof PRODUCTS)[number];

export const PRODUCT_LABELS: Record<string, string> = {
  agri_pos: "Agri POS",
  pharma_pos: "Pharma POS",
  supermarket_pos: "Supermarket POS",
  produce_system: "Produce System",
  car_sales_system: "Car Sales System",
  school_manager: "School Management",
  secondary_manager: "Secondary Management",
  campus_manager: "Campus Management",
  property_manager: "Property Management",
  membership_manager: "Membership Management",
  restaurant_manager: "Restaurant Management",
  social_manager: "Social Manager",
};
