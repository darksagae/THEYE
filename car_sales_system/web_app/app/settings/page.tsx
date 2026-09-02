import { GlassCard, GlassGrid, GlassKpiCard, branches } from "@theye/web-core";

import { Page } from "../../lib/page.tsx";
import { PRODUCT_NAME } from "../../lib/product.ts";

export const dynamic = "force-dynamic";

/**
 * What this web can and cannot do, said out loud.
 *
 * A settings page that offered to change the counter's configuration would be
 * lying: the till owns its own profile, and the sync runs one way for
 * everything on this page. So this says what is true and points at where the
 * settings actually are.
 */
export default async function Settings() {
  return (
    <Page path="/settings" load={(s) => branches(s)}>
      {(sites) => (
        <>
          <GlassGrid>
            <GlassKpiCard label="Product" value={PRODUCT_NAME} />
            <GlassKpiCard label="Offices synced" value={sites.length} />
          </GlassGrid>

          <GlassCard
            title="Where your settings live"
            note="Prices, staff, receipt layouts and the drawer's opening float
                  are all set at the counter, on the machine that holds them.
                  This web is a copy of the records, not a second place to
                  change them — which is why one till can never disagree with
                  another about what it was told."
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
                No office machine has synced yet. Bind one from its Settings screen and
                it will appear here.
              </p>
            )}
          </GlassCard>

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
