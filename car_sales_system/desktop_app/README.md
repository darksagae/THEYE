# Car Sales Management

A THEYE desktop app for used-car dealerships — customer, vehicle and invoice
records, with twenty selectable invoice formats
(`lib/services/pdf/invoice_format_pdfs.dart`) covering the URA import-tax
breakdown a Ugandan car sale carries.

White-labeled per company through the setup wizard: company name, logo, bank
details and invoice format are all set there, never hardcoded. There is no
bundled branding — a fresh install shows the company's own name and initials
until a logo is uploaded.

**Known state:** this app does not currently compile — `flutter analyze`
reports errors in several screens that were truncated when the product was
copied from its original single-dealer codebase (see `tool/render_invoices.dart`
for the detail and a harness that renders every invoice format without needing
the app itself to build).

See `car_sales_system/mobile_app/` for the paired control-center app.
