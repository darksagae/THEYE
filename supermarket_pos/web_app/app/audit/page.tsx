import { GlassCard, GlassTable, resource } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { formatWhen } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

interface AuditRow extends Record<string, unknown> {
  id: number;
  branch?: string;
  at: string;
  operator: string;
  action: string;
  details: string;
}

export default async function Audit() {
  return (
    <Page path="/audit" load={(s) => resource<AuditRow>("audit", s)}>
      {(rows) => (
        <GlassCard
          title="Audit ledger"
          note="Who did what at the counter. Append-only there and read-only
                here — this page cannot change what it shows, which is the
                point of an audit trail."
        >
          <div style={{ marginTop: 16 }}>
            <GlassTable
              rows={rows}
              rowKey={(r) => `${r.branch ?? ""}::${r.id}`}
              empty="Nothing has been recorded yet."
              columns={[
                { key: "at", header: "When", cell: (r) => formatWhen(r.at) },
                { key: "who", header: "Who", cell: (r) => r.operator },
                { key: "action", header: "Action", cell: (r) => r.action },
                {
                  key: "details",
                  header: "Details",
                  cell: (r) => String(r.details || "—"),
                },
              ]}
            />
          </div>
        </GlassCard>
      )}
    </Page>
  );
}
