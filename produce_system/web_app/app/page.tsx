import { GlassCard } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { TruckTable, loadTrucks } from "../lib/trucks.tsx";

export const dynamic = "force-dynamic";

/**
 * A dashboard with no money on it, because this product keeps no journal.
 *
 * Asking the portal for a summary here would return an empty object — the
 * yard has no accounts, no expenses and no shifts — so the dashboard is the
 * yard's own record instead: what has been weighed, and what is still open.
 */
export default async function Dashboard() {
  return (
    <Page path="/" load={(s) => loadTrucks(s, "trucks")}>
      {({ trucks, bags }) => (
        <>
          <TruckTable
            trucks={trucks.slice(0, 25)}
            bags={bags}
            title="Recent trucks"
            note="The last twenty-five through the yard. Offloading and Onloading have the full lists."
          />
          <GlassCard
            title="This is the web copy"
            note="Everything here came from the yard's last sync. The yard
                  machine is still where the scale writes, and nothing on this
                  page can change a weight."
          />
        </>
      )}
    </Page>
  );
}
