import { SignIn } from "@theye/web-core";

import { PRODUCT_NAME } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

export default async function SignInPage({
  searchParams,
}: {
  searchParams: Promise<{ next?: string }>;
}) {
  const { next } = await searchParams;
  // Only a path, never a full URL: `?next=https://elsewhere` would turn the
  // sign-in form into an open redirect that arrives with somebody's trust.
  const safe = next && next.startsWith("/") && !next.startsWith("//") ? next : "/";
  return <SignIn productName={PRODUCT_NAME} next={safe} />;
}
