# THEYE Store (Next.js) — not the live storefront

**theye.7void.uk is not served from here.** It is a separate Vite app in the
`software` repo; you can tell them apart from the page source
(`/assets/index-*.js` there, `/_next/static/` here) and from the title. The
live site links release bundles straight out of the download bucket by the
object keys the build workflows write — `<name>-Setup.exe`,
`<name>-windows-portable.zip`, `<name>-linux-x64.tar.gz`,
`<name>-x86_64.AppImage`.

What this package still does is receive notifications from installed apps at
`POST /api/notify`. Its own landing page lists 5 of the 14 products and links
them at `/downloads/<id>_<platform>_x64.zip`, a path under `public/downloads/`
that is gitignored and empty — so those buttons 404, and have since the
bundles moved to object storage. Fix the links to the bucket, or drop the
page, before pointing any domain at this.

## Run locally

```bash
cd store_website
npm install
npm run dev        # http://localhost:3000
```

## Deploy (Vercel)

```bash
vercel             # preview
vercel --prod      # production, then point theye.7void.uk at the project
```

### Environment variables (all optional)

| Variable | Purpose |
|---|---|
| `DEVELOPER_WEBHOOK_URL` | Slack/Discord/Telegram-style webhook that receives every notification as JSON `{text}` |
| `RESEND_API_KEY` | Send notifications by e-mail via Resend when no webhook delivered |
| `DEVELOPER_EMAIL` | Recipient for e-mails (default `support@7void.uk`) |

Without any of these, every request is still visible in the Vercel function
logs and the apps keep their WhatsApp fallback for offline installs.

## Publishing builds

Drop the release zips into `public/downloads/` using these exact names:

```
car_sales_system_windows_x64.zip   car_sales_system_linux_x64.zip
agri_pos_windows_x64.zip           agri_pos_linux_x64.zip
pharma_pos_windows_x64.zip         pharma_pos_linux_x64.zip
supermarket_pos_windows_x64.zip    supermarket_pos_linux_x64.zip
produce_system_windows_x64.zip     produce_system_linux_x64.zip
```

Linux zips are produced by the repo's release script into `../dist/`.
Windows zips must be built on a Windows machine (`flutter build windows
--release`, zip the `build/windows/x64/runner/Release` folder) — Flutter
cannot cross-compile Windows binaries from Linux.

> Note: Vercel static files suit small/medium zips. If bundles grow past
> ~100 MB, host them on object storage (e.g. Vercel Blob or R2) and change
> the download hrefs on the landing page.
