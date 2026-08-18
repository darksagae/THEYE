# Web Platforms

Planned and in-development web applications for store, control centers, and customer-facing sites.

## Existing Platforms

- **software.7void.uk** (`store_website/`) — Product download store and distribution
- **accesstheye.7void.uk** (`access_portal/`) — Customer account creation and control-center API
- **website_template/** — Customizable website starter for end customers

## New Platforms (Planned)

[To be added via proposal process — see `../PROPOSALS/TEMPLATE.md`]

### Template: Adding a New Web Platform

1. Create proposal: `../PROPOSALS/[platform-name]/PROPOSAL.md`
2. Update main roadmap: `../ROADMAP.md`
3. Once approved:
   - Create Next.js project: `../../[platform-name]/`
   - Register domain (Cloudflare)
   - Create Vercel project
   - Link Vercel to domain (CNAME, DNS-only gray cloud)

### Technical Requirements

All web platforms follow this stack:

**Stack:** Next.js + React + TypeScript  
**Hosting:** Vercel (auto-deploy from GitHub)  
**Database:** Postgres (Neon) if needed  
**DNS:** Cloudflare (DNS-only, not proxied — required for Vercel SSL)  
**Authentication:** OAuth 2.0 (Google, GitHub) or Postgres session-based  

### Deployment Checklist

- [ ] Next.js project created with `create-next-app`
- [ ] Vercel account and project created
- [ ] Domain registered or transferred to Cloudflare
- [ ] Cloudflare DNS configured (gray cloud)
- [ ] Vercel linked to domain
- [ ] Environment variables added (`.env.local`)
- [ ] GitHub Actions workflow configured
- [ ] First deployment successful
- [ ] SSL certificate auto-issued
- [ ] Monitoring/alerts configured

### Architecture Patterns

#### Public Site (No Auth)
- Example: `software.7void.uk`
- No database required, or read-only public data
- Static generation where possible (ISR)
- CDN caching headers

#### Customer Portal (Auth Required)
- Example: `accesstheye.7void.uk`
- Postgres + session management
- Role-based access control (RBAC)
- API routes for control apps
- Rate limiting for API endpoints

#### Custom Customer Sites (White-Label)
- Example: `website_template/`
- Customers brand and deploy their own copy
- Customizable via setup wizard
- Optional e-commerce, contact forms
- Analytics integration

---

See `../PROPOSALS/TEMPLATE.md` to propose a new platform.
