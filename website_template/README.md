# THEYE Client Website Template

The customer-facing website for any THEYE product client — the equivalent of
nsbmotors.com in the NSB system, built in its own web stack (Next.js), not
Flutter.

## When a client answers "website: yes"

The questionnaire sends you their desired domain via `/api/notify`. Then:

1. Copy this folder to a new repo/project for the client.
2. Edit `site.config.json` — name, tagline, colors, phone, WhatsApp, e-mail,
   address, socials, services. The `product` field records which THEYE
   product they run.
3. Drop their logo (the same one they uploaded in the setup wizard) at
   `public/logo.png`.
4. `npm install && npm run build` to verify, then `vercel --prod` and attach
   the client's registered domain.

One template serves all five categories — only the config and logo change.
Extend per client as needed (stock listings, galleries, forms); this base
gives every client a professional presence on day one.
