import { Page } from "../../lib/page.tsx";
import { TruckTable, loadTrucks } from "../../lib/trucks.tsx";

export const dynamic = "force-dynamic";

export default async function Trucks () {
  return (
    <Page path="/trucks" load={(s) => loadTrucks(s, "trucks")}>
      {({ trucks, bags }) => (
        <TruckTable
          trucks={trucks}
          bags={bags}
          title="All trucks"
          note="Everything the yard has weighed, coming in and going out."
        />
      )}
    </Page>
  );
}
