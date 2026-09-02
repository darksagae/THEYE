import { GlassCard, GlassGrid, GlassKpiCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatCount } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface Customer extends Record<string, unknown> {
  id: number;
  branch?: string;
  name: string;
  email: string | null;
  phone: string | null;
  city: string | null;
  company: string | null;
}

export default async function Customers() {
  return (
    <Page path="/customers" load={(s) => resource<Customer>("customers", s)}>
      {(rows) => (
        <>
          <GlassGrid>
            <GlassKpiCard label="Customers" value={formatCount(rows.length)} />
            <GlassKpiCard
              label="Companies"
              value={formatCount(
                new Set(rows.map((r) => r.company).filter(Boolean)).size,
              )}
            />
          </GlassGrid>

          <GlassCard title="Customers" note="Everyone the dealership has sold to or quoted.">
            <div style={{ marginTop: 16 }}>
              <GlassTable
                rows={rows}
                rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
                empty="No customers have synced yet."
                columns={[
                  { key: "name", header: "Name", cell: (r) => r.name },
                  { key: "company", header: "Company", cell: (r) => r.company || "—" },
                  { key: "phone", header: "Phone", cell: (r) => r.phone || "—" },
                  { key: "email", header: "Email", cell: (r) => r.email || "—" },
                  { key: "city", header: "City", cell: (r) => r.city || "—" },
                ]}
              />
            </div>
          </GlassCard>
        </>
      )}
    </Page>
  );
}
