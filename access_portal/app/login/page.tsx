import Link from "next/link";
import { redirect } from "next/navigation";

import { currentSession } from "@/lib/current-user";
import LoginForm from "./login-form";

export const metadata = { title: "Sign in — THEYE Access Portal" };

export default async function LoginPage() {
  if (await currentSession()) redirect("/dashboard");

  return (
    <main className="wrap wrap--narrow">
      <div className="badge">THEYE</div>
      <h1>Sign in</h1>
      <p className="lede">
        Use the portal account for your company. These are the same credentials
        your control app asks for.
      </p>
      <LoginForm />
      <p className="muted center" style={{ marginTop: 20 }}>
        No account yet? <Link href="/signup">Create one with your license key</Link>
      </p>
    </main>
  );
}
