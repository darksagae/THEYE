import { outboxRoute } from "@theye/web-core/control-routes";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export const GET = outboxRoute();
