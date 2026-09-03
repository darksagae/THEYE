import { GlassCard, GlassGrid, GlassKpiCard, resource, summary } from "@theye/web-core";

import { Page } from "../lib/page.tsx";
import { formatCount, formatMoney } from "../lib/product.ts";
import { isOutstanding } from "../lib/codes.ts";

export const dynamic = "force-dynamic";

interface Invoice extends Record<string, unknown> {
  status: number;
  firstInstallmentUGX: number;
  secondInstallmentUGX: number;
}

interface Vehicle extends Record<string, unknown> {
  status: string;
  isActive: number;
}

/**
 * The dealership's dashboard.
 *
 * The money comes from the invoices rather than from the portal's journal
 * tiles: this product posts no double-entry journal, so `salesToday` and
 * `salesWeek` are absent from its summary and the tiles that read them are
 * simply not rendered.
 */
export default async function Dashboard() {
  return (
    <Page
      path="/"
      load={async (s) => ({
        sum: await summary(s),
        invoices: await resource<Invoice>("invoices", s).catch(() => []),
        vehicles: await resource<Vehicle>("vehicles", s).catch(() => []),
      })}
    >
      {({ sum, invoices, vehicles }) => {
        const owing = invoices.filter((r) => isOutstanding(r.status));
        const owed = owing.reduce(
          (t, r) =>
            t +
            Number(r.firstInstallmentUGX ?? 0) +
            Number(r.secondInstallmentUGX ?? 0),
          0,
        );
        const inStock = vehicles.filter(
          (v) => Number(v.isActive) === 1 && String(v.status) === "inStock",
        );

        return (
          <>
            <GlassGrid>
              <GlassKpiCard label="On the yard" value={formatCount(inStock.length)} />
              <GlassKpiCard
                label="Owed on invoices"
                value={formatMoney(owed)}
                delta={`${formatCount(owing.length)} open`}
                direction={owing.length > 0 ? "down" : "up"}
              />
              {"salesToday" in sum ? (
                <GlassKpiCard
                  label="Taken today"
                  value={formatMoney(sum.salesToday)}
                />
              ) : null}
              {"expensesMonth" in sum ? (
                <GlassKpiCard
                  label="Spent this month"
                  value={formatMoney(sum.expensesMonth)}
                />
              ) : null}
            </GlassGrid>

            <GlassCard
              title="This is the web copy"
              note="Everything here came from the office's last sync. The office
                    machine is still where the records live, and nothing on this
                    page can change them."
            />
          </>
        );
      }}
    </Page>
  );
}
