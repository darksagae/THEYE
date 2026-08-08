import Link from "next/link";
import { redirect } from "next/navigation";

import { currentSession } from "@/lib/current-user";

export default async function Home() {
  // Someone already signed in has no use for the marketing page.
  if (await currentSession()) redirect("/dashboard");

  return (
    <main className="wrap wrap--narrow">
      <div className="badge">THEYE</div>
      <h1>Access Portal</h1>
      <p className="lede">
        The cloud control centre for THEYE business systems. Sign in to watch
        your company&apos;s sales, stock, debtors and books from anywhere — the
        same account works in your product&apos;s control app.
      </p>

      <div className="panel">
        <div className="btn-row" style={{ marginTop: 0 }}>
          <Link href="/login">
            <button type="button">Sign in</button>
          </Link>
          <Link href="/signup">
            <button type="button" className="secondary">
              Create an account
            </button>
          </Link>
        </div>
        <p className="muted" style={{ marginTop: 16 }}>
          Creating an account needs the license key 7VoidLabs issued with your
          purchase. Don&apos;t have the software yet?{" "}
          <a href="https://software.7void.uk">Browse the products</a>.
        </p>
      </div>

      <h2>How it fits together</h2>
      <ol className="muted" style={{ marginTop: 12, paddingLeft: 18 }}>
        <li>Download your system from software.7void.uk and install it.</li>
        <li>Create your account here with your license key.</li>
        <li>
          Put those credentials into the setup wizard&apos;s cloud mode so the
          till syncs up.
        </li>
        <li>
          Sign in to the control app on your phone or laptop with the same
          credentials.
        </li>
      </ol>
    </main>
  );
}
