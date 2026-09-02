/**
 * This product's `Page`, from the shared one.
 *
 * The whole of what makes it this product's is the config below; the sign-in
 * redirect, the resource catalogue and the failure card are `web_core`'s.
 */

import { makePage } from "@theye/web-core";

import { NAV, PRODUCT, PRODUCT_NAME } from "./product.ts";

export const { Page, requireSession } = makePage({
  product: PRODUCT,
  productName: PRODUCT_NAME,
  nav: NAV,
});
