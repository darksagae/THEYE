import AdminConsole from "./admin-console";

export const metadata = { title: "7VoidLabs admin — THEYE Access Portal" };

/**
 * The operator's console: create the control database, issue licence keys.
 *
 * Both actions existed only as API routes, which meant the two things
 * 7VoidLabs has to do — set the portal up once, and mint a key for every
 * customer for ever — could only be done from a devtools console with a
 * hand-written `fetch`. Issuing a key is not a one-off; it is the sales
 * process.
 *
 * Deliberately not linked from the landing page, the dashboard or anywhere
 * else. It is our tool, not a customer's, and the URL plus `ADMIN_SECRET` is
 * the gate — the page itself holds nothing and renders for anyone.
 */
export default function AdminPage() {
  return (
    <main className="wrap">
      <div className="badge">7VoidLabs</div>
      <h1>Portal admin</h1>
      <p className="lede">
        Set the portal up, and issue the licence keys customers type into
        sign-up. Everything here needs the <code className="mono">
        ADMIN_SECRET</code> from the deployment&apos;s environment variables.
      </p>
      <AdminConsole />
    </main>
  );
}
