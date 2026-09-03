import { Page } from "../../lib/page.tsx";
import { TruckTable, loadTrucks } from "../../lib/trucks.tsx";

export const dynamic = "force-dynamic";

export default async function Onloading () {
  return (
    <Page path="/onloading" load={(s) => loadTrucks(s, "onloading")}>
      {({ trucks, bags }) => (
        <TruckTable
          trucks={trucks}
          bags={bags}
          title="Onloading"
          note="What went out — trucks loaded at the yard, with what each weighed."
        />
      )}
    </Page>
  );
}
