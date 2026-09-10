import Link from "next/link";
import { redirect } from "next/navigation";

import { currentSession } from "@/lib/current-user";
import { normalizeLicenseKey } from "@/lib/auth";
import SignupForm from "./signup-form";

export const metadata = { title: "Create an account — THEYE Access Portal" };

export default async function SignupPage({
  searchParams,
}: {
  searchParams: Promise<{ key?: string }>;
}) {
  if (await currentSession()) redirect("/dashboard");

  // Carried straight over from /buy, so a buyer who has just been issued a key
  // does not have to retype twenty characters they have never seen before.
  const { key } = await searchParams;
  const initialKey = normalizeLicenseKey(String(key ?? ""));

  return (
    <main className="wrap wrap--narrow">
      <h1>Create your account</h1>
      <p className="lede">
        This creates your company&apos;s private cloud workspace. You&apos;ll
        need the license key issued with your purchase.
      </p>
      <SignupForm initialKey={initialKey} />
      <p className="muted center" style={{ marginTop: 20 }}>
        No key yet? <Link href="/buy">Get one now</Link> · Already registered?{" "}
        <Link href="/login">Sign in</Link>
      </p>
    </main>
  );
}
