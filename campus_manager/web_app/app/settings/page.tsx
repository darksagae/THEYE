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
            <GlassKpiCard label="Registries synced" value={sites.length} />
          </GlassGrid>

          <GlassCard
            title="Where your settings live"
            note="Fee structures, semesters, programmes, grade bands and the
                  institution's own details are all set at the registry, on the machine
                  that holds them. This web is a copy of the records, not a
                  second place to change them."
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
                No registry machine has synced yet. Bind one from its Settings
                screen and it will appear here.
              </p>
            )}
          </GlassCard>

          <GlassCard
            title="Why there is no Staff page"
            note="The staff table never leaves the registry machine — it carries
                  usernames and password hashes, and the sync's allowlist
                  refuses it by name. A Staff page here could only ever show
                  nothing, and offering one would suggest otherwise."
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
