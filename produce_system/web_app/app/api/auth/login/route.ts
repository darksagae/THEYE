import { loginRoute } from "@theye/web-core";

import { PRODUCT } from "../../../../lib/product.ts";

export const runtime = "nodejs";
export const POST = loginRoute({ product: PRODUCT });
