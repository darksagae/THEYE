import Link from "next/link";
import { redirect } from "next/navigation";

import { currentSession } from "@/lib/current-user";
import SignupForm from "./signup-form";

export const metadata = { title: "Create an account — THEYE Access Portal" };

export default async function SignupPage() {
  if (await currentSession()) redirect("/dashboard");

  return (
    <main className="wrap wrap--narrow">
      <div className="badge">THEYE</div>
      <h1>Create your account</h1>
      <p className="lede">
        This creates your company&apos;s private cloud workspace. You&apos;ll
        need the license key 7VoidLabs issued with your purchase.
      </p>
      <SignupForm />
      <p className="muted center" style={{ marginTop: 20 }}>
        Already registered? <Link href="/login">Sign in</Link>
      </p>
    </main>
  );
}
