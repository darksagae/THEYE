import Link from "next/link";
import { redirect } from "next/navigation";

import { currentSession } from "@/lib/current-user";

export default async function Home() {
  // Someone already signed in has no use for the marketing page.
  if (await currentSession()) redirect("/dashboard");

  return (
    <main className="wrap">
      <section className="hero">
        <span className="badge">Cloud control centre</span>
        <h1>Your business, from anywhere you are</h1>
        <p className="lede">
          THEYE systems run on the counter with the internet off. This is where
          the owner watches them from somewhere else — today&apos;s takings,
          what is running low, who owes what, and the books behind it all. The
          same account signs in to your product&apos;s control app.
        </p>
        <div className="btn-row">
          <Link href="/login">
            <button type="button">Sign in</button>
          </Link>
          <Link href="/signup">
            <button type="button" className="secondary">
              Create an account
            </button>
          </Link>
          <Link href="/buy">
            <button type="button" className="secondary">
              Get a licence
            </button>
          </Link>
        </div>
        <p className="muted" style={{ marginTop: 14 }}>
          Creating an account needs a licence key, and{" "}
          <Link href="/buy">you can issue yourself one now</Link>. Don&apos;t
          have a system yet?{" "}
          <a href="https://theye.7void.uk">Browse the products</a>.
        </p>
      </section>

      <h2>What you see once you are in</h2>
      <div className="cards">
        <div className="card">
          <h3>The day&apos;s money</h3>
          <p>
            Sales today and this week, expenses for the month, and what debtors
            still owe — read from the till&apos;s own figures, not re-keyed.
          </p>
        </div>
        <div className="card">
          <h3>Stock and staff</h3>
          <p>
            What has fallen below its reorder level, and who is on shift right
            now.
          </p>
        </div>
        <div className="card">
          <h3>The keys to your workspace</h3>
          <p>
            The connection string your system syncs to, and the address your
            control app signs in at. Both are yours alone.
          </p>
        </div>
      </div>

      <h2>How it fits together</h2>
      <ol className="steps">
        <li>
          <div>
            <strong>Install your system</strong>
            <span>
              Download it from theye.7void.uk and set it up on the counter
              machine.
            </span>
          </div>
        </li>
        <li>
          <div>
            <strong>Create your account here</strong>
            <span>
              Your licence key decides which system the account opens, and
              builds your company its own private database.
            </span>
          </div>
        </li>
        <li>
          <div>
            <strong>Point the till at the cloud</strong>
            <span>
              Paste the connection string from your dashboard into the setup
              wizard&apos;s cloud mode. The till keeps working offline either
              way; it just catches the cloud up when there is a line.
            </span>
          </div>
        </li>
        <li>
          <div>
            <strong>Sign in from anywhere</strong>
            <span>
              The same username and password work here and in the control app
              on your phone.
            </span>
          </div>
        </li>
      </ol>
    </main>
  );
}
