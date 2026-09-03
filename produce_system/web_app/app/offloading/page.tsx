import { Page } from "../../lib/page.tsx";
import { TruckTable, loadTrucks } from "../../lib/trucks.tsx";

export const dynamic = "force-dynamic";

export default async function Offloading () {
  return (
    <Page path="/offloading" load={(s) => loadTrucks(s, "offloading")}>
      {({ trucks, bags }) => (
        <TruckTable
          trucks={trucks}
          bags={bags}
          title="Offloading"
          note="What came in — trucks unloaded at the yard, with what each weighed."
        />
      )}
    </Page>
  );
}
