# THEYE Setup Questionnaire Specification

Every product downloaded from software.7void.uk runs a first-run questionnaire
that fully brands and configures it for the buying company. The reference
install used during development stays untouched; no client ever reuses its
credentials.

## Shared questions (all products)

1. **Company name** — min 4 characters, max 10 words. Replaces the old
   brand everywhere: window title, login, documents, e-mails, WhatsApp.
2. **Logo upload** — PNG, transparent background, square, 512×512 px minimum
   (1024×1024 recommended), max 1 MB. Used on screens, document headers AND
   the document watermark.
3. **Offline only / Online only / Both** — decides local DB, per-client cloud
   database (Neon Postgres provisioned per company; Car Sales clients also get
   their own AWS), or hybrid sync.
4. **Document format** — Car Sales: one of twenty selectable invoice formats
   (`car_sales_system/desktop_app/lib/services/pdf/invoice_format_pdfs.dart`).
   POS/till products: one of twenty selectable receipt designs across four
   paper sizes — 80 mm and 58 mm thermal roll, A5, A4
   (`shared/theye_receipts/`), picked in Settings and stored per company as
   `receiptFormat`.
5. **Bank information** — printed on documents in entry order: payee, bank
   name, bank address, bank code, branch code, SWIFT, account № (UGX), account
   № (USD), mobile money name/number.
6. **Address & socials** — address line, @handle, Facebook, Instagram, TikTok,
   WhatsApp — appear on the document footer as entered.
7. **Signature block** — signature image OR QR code (auto-filled with company
   contacts) OR stamp image. Replaces the old tagline banner.
8. **Control center** — phone app / desktop app / both.
9. **Website** — yes/no; yes ⇒ domain name field ⇒ developer notified
   (store API, WhatsApp/e-mail fallback) to register the domain.

## POS-only questions (Agri / Pharma / Supermarket)

- **Barcode label printer?** yes/no — enables "print label" on products.
- **Barcode scanner?** yes/no — enables scan-to-sell at the POS terminal;
  otherwise manual product search.

## Produce System-only questions

- **Do you have separate staff?** — "Owner only / owner is the manager"
  (single account) vs "Manager + staff" (separated accounts).

## Reminders — customizable things not in the original list

Flagged for the owner to confirm (all have sensible defaults):

1. **Currency & exchange rate** — UGX assumed; default USD rate customizable.
2. **Receipt/invoice numbering prefix** — e.g. INV-/RCP- + company initials.
3. **TIN / tax registration number** — many buyers must print it on documents.
4. **Receipt footer message** — "Goods once sold…", return policy, thank-you.
5. **Admin account creation** — first username/password made during setup,
   not shipped defaults.
6. **Low-stock threshold default** — 5, editable per product (POS systems).
7. **Language / date format** — for future localization.
8. **Backup schedule** — offline-only companies need an export/backup nudge.
9. **License / machine lock** — per-machine activation is developer-managed;
   the lock message is generic, never hardcoded to any one company's brand.
10. **VAT/tax on receipts** — whether prices are tax-inclusive and whether a
    tax line prints.
11. **Produce System pay rules** — bag rates (below 150 kg = 1,000 UGX,
    150 kg+ = 1,500 UGX) should be editable, rates change over time.
12. **Units** — Agri POS sells by piece/kg/bag; unit per product.

## Per-client cloud provisioning

On "online" or "both": 7VoidLabs provisions a dedicated Neon Postgres database
per client (Car Sales also gets client-owned AWS). Credentials are written into
the client's company profile — never shared between companies, never carried
over from the reference install.
