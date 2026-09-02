import { GlassCard, GlassGrid, GlassKpiCard, branches } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { PRODUCT_NAME } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

export default async function Settings() {
  return (
    <Page path="/settings" load={(s) => branches(s)}>
      {(sites) => (
        <>
          <GlassGrid>
            <GlassKpiCard label="Product" value={PRODUCT_NAME} />
            <GlassKpiCard label="Yards synced" value={sites.length} />
          </GlassGrid>

          <GlassCard
            title="Why there are no books here"
            note="This product keeps no journal and no chart of accounts — the
                  yard weighs and records, and the money is settled elsewhere.
                  A Books tab would show a trial balance of nought against
                  nought, which is a page pretending to be about money."
          >
            {sites.length > 0 ? (
              <ul style={{ marginTop: 16, paddingLeft: 20 }}>
                {sites.map((s) => (
                  <li key={s.id} className="glass-card__note">
                    {s.name}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="glass-card__note" style={{ marginTop: 16 }}>
                No yard machine has synced yet. Bind one from its Settings
                screen and it will appear here.
              </p>
            )}
          </GlassCard>

          <GlassCard
            title="Where your settings live"
            note="Commodities, prices and staff are set at the yard, on the
                  machine the scale is wired to. This web is a copy of the
                  records, not a second place to change them."
          />

          <GlassCard
            title="Forgotten a password?"
            note="Sign out, then choose “I have forgotten my username or
                  password” and answer the question your administrator set. If
                  no question was set, your administrator can reset it for you —
                  or write to support@7void.uk."
          />
        </>
      )}
    </Page>
  );
}
