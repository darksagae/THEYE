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
            <GlassKpiCard label="Machines synced" value={sites.length} />
          </GlassGrid>

          <GlassCard
            title="Why there is no Connections page"
            note="`channels` holds the OAuth tokens that let this product post
                  on your behalf, and it is deliberately absent from the sync's
                  allowlist — it never leaves the desktop. A Connections page
                  here could only ever show nothing, and offering one would
                  suggest otherwise. That is also why the Queue names a channel
                  by number: no name for it ever reaches the cloud."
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
                No machine has synced yet. Bind one from its Settings screen and
                it will appear here.
              </p>
            )}
          </GlassCard>

          <GlassCard
            title="Where the posting happens"
            note="The worker that talks to the platforms runs from the desktop,
                  not from here. Something shown as queued may already have gone
                  out, and nothing on this web can send, retry or cancel it."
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
