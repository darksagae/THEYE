import { brandingRoute } from "@theye/web-core";

export const runtime = "nodejs";
const route = brandingRoute();
export const GET = route.GET;
export const POST = route.POST;
