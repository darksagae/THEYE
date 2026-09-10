import { securityQuestionRoute } from "@theye/web-core";

export const runtime = "nodejs";
const route = securityQuestionRoute();
export const GET = route.GET;
export const POST = route.POST;
