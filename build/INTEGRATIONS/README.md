# Integrations & APIs

Planned third-party integrations, APIs, and external service connections.

## Existing Integrations

### Infrastructure
- **Neon Postgres** — Cloud database for multi-tenant provisioning
- **Vercel** — Hosting for Next.js apps (store, access portal, customer sites)
- **Cloudflare** — DNS and domain management for `7void.uk`
- **GitHub** — Version control and CI/CD

### Payment & Financial
- [None currently documented]

### Inventory & Supply Chain
- [None currently documented]

### Analytics & Reporting
- [None currently documented]

### Communication
- [None currently documented]

### Social publishing

| Integration | Status | Proposal |
|---|---|---|
| Meta Graph API (Facebook Pages + Instagram) | 📋 Researched | [social-manager](../PROPOSALS/social-manager/PROPOSAL.md) |
| YouTube Data API v3 | 📋 Researched | as above |
| TikTok Content Posting API | 📋 Researched — **gated on TikTok audit** | as above |

Constraints are written up in
[RESEARCH/social-platforms.md](../RESEARCH/social-platforms.md). Three of them
break the offline-first architecture rule below, and are worth reading before
anyone plans against it: Instagram will not accept uploaded bytes (media must
sit at a publicly reachable URL), TikTok access tokens expire every 24 hours,
and a scheduled post has to fire when the operator's machine is off. This is
the first planned integration that genuinely cannot be optional-and-cached.

### AI & Automation
- [None currently documented]

## New Integrations (Planned)

[To be added via proposal process — see `../PROPOSALS/TEMPLATE.md`]

### Template: Adding an Integration

1. Create proposal: `../PROPOSALS/[integration-name]/PROPOSAL.md`
   - Include authentication strategy
   - Document API endpoints required
   - List which THEYE products use this

2. Update main roadmap: `../ROADMAP.md`

3. Implementation checklist:
   - [ ] API authentication configured (API keys, OAuth, webhooks)
   - [ ] Sandbox/test environment validated
   - [ ] Error handling and retry logic
   - [ ] Rate limiting respected
   - [ ] Sensitive data (credentials) in environment variables
   - [ ] Documentation in respective product's README
   - [ ] Unit tests for integration layer
   - [ ] Monitoring/logging for API calls

### Integration Categories

#### Payment Processors
- Stripe, PayPal, Flutterwave, etc.
- Used by: Store checkout, customer invoices, POS refunds
- Auth: API key or OAuth
- Type: REST API or Webhook

#### Inventory/Supply Chain
- Warehouse systems, barcode scanning, tracking
- Used by: POS systems (all products)
- Auth: API key, database connection, or system sync
- Type: Database sync, REST API, or file import/export

#### Communication
- Email (SendGrid, Mailgun)
- SMS (Twilio)
- Slack, WhatsApp business
- Used by: Alerts, order notifications, customer comms
- Auth: API key
- Type: REST API or Webhook

#### Analytics & Reporting
- Google Analytics, Mixpanel, Segment
- Used by: Web platforms, optionally POS
- Auth: Tracking ID or API key
- Type: Client-side SDK or server-side API

#### AI & Automation
- LLMs (OpenAI, Anthropic), automation (Make.com, Zapier)
- Used by: Smart recommendations, customer support automation
- Auth: API key
- Type: REST API

---

## Integration Architecture

### At the POS (Desktop App)
- Integrations run locally or via control app API
- External API calls should be optional (offline-first)
- Cached responses for reliability
- Batch sync when online

### At the Web Platform
- Integrations in Next.js `/api/` routes
- Server-side only (credentials never exposed to browser)
- Rate limiting and error handling
- Webhook handlers for async notifications

### At the Control Center
- Integrations configured per customer
- API keys stored encrypted in database
- Test button to validate credentials
- Activity logs for audit trail

---

See `../PROPOSALS/TEMPLATE.md` to propose an integration.
