import Link from "next/link";

import BuyForm from "./buy-form";
import { paymentsSkipped } from "@/lib/payments";

export const metadata = { title: "Get a license — THEYE Access Portal" };

/**
 * Where a buyer arrives from the store site, and the reason nobody has to wait
 * for 7VoidLabs to be awake.
 */
export default function BuyPage() {
  const free = paymentsSkipped();

  return (
    <main className="wrap wrap--narrow">
      <h1>Get your license</h1>
      <p className="lede">
        Choose the system your business runs, and the key to unlock its cloud
        is issued straight away. You&apos;ll use it on the next screen to
        create your company&apos;s workspace.
      </p>

      {free && (
        <p className="notice">
          Online payment is being set up. Until it is live, licenses are issued
          free of charge.
        </p>
      )}

      <BuyForm />

      <p className="muted center" style={{ marginTop: 20 }}>
        Already have a key? <Link href="/signup">Create your account</Link>
      </p>
    </main>
  );
}
