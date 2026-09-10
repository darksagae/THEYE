import { brandingLookupRoute } from "@theye/web-core";

import { PRODUCT } from "../../../../lib/product.ts";

export const runtime = "nodejs";
export const POST = brandingLookupRoute({ product: PRODUCT });
