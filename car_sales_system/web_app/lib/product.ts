/**
 * What makes this web Car Sales' rather than one of the other eleven.
 *
 * This is the one product on **charcoal**. It has never been navy — its
 * panels are neutral greys and its accent is a silver kept under the name
 * `accentBlue` because the desktop reads that name in 385 places. Its web
 * paints from the same palette file, so the two match by construction.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "car_sales_system";
export const PRODUCT_NAME = "Car Sales";
export const THEME = charcoal;

/**
 * The sidebar.
 *
 * There is no tax tab. The URA rate tables — `ura_cif_database`,
 * `vehicle_tax_rates`, `exchange_rate_cache` — are deliberately absent from
 * this product's cloud allowlist: a rate card the same for every dealership
 * in the country, tens of thousands of rows, and not a record of anything a
 * dealership did. The desktop calculates with them; the web reads what was
 * calculated.
 */
export const NAV: NavSection[] = [
  {
    items: [{ href: "/", label: "Dashboard", resource: "summary" }],
  },
  {
    heading: "The yard",
    items: [
      { href: "/vehicles", label: "Vehicles", resource: "vehicles" },
      { href: "/customers", label: "Customers", resource: "customers" },
    ],
  },
  {
    heading: "Money",
    items: [
      { href: "/invoices", label: "Invoices", resource: "invoices" },
      { href: "/payments", label: "Payments", resource: "payments" },
      { href: "/chasing", label: "Chasing", resource: "demand-letters" },
      { href: "/books", label: "Books", resource: "books" },
      { href: "/expenses", label: "Expenses", resource: "expenses" },
    ],
  },
  {
    items: [
      { href: "/audit", label: "Audit", resource: "audit" },
      { href: "/settings", label: "Settings" },
    ],
  },
];

/**
 * The locale and currency, as data rather than as a formatter.
 *
 * A `"use client"` component cannot be handed a function from a server page —
 * props cross that boundary as JSON, and Next.js throws at render rather than
 * at build, so `next build` passes and the page 500s in front of somebody.
 * These two strings cross it fine, and `formatMoney` below is built from the
 * same pair, so a page and the form on it cannot drift apart.
 */
export const MONEY = { locale: "en-UG", currency: "UGX" } as const;

const money = new Intl.NumberFormat(MONEY.locale, {
  style: "currency",
  currency: MONEY.currency,
  maximumFractionDigits: 0,
});

export function formatMoney(value: unknown): string {
  const n = Number(value ?? 0);
  return Number.isFinite(n) ? money.format(n) : money.format(0);
}

export function formatCount(value: unknown): string {
  const n = Number(value ?? 0);
  return Number.isFinite(n) ? n.toLocaleString("en-UG") : "0";
}

export function formatWhen(value: unknown): string {
  const raw = String(value ?? "");
  if (!raw) return "";
  const d = new Date(raw);
  if (Number.isNaN(d.getTime())) return raw;
  return d.toLocaleString("en-UG", { dateStyle: "medium", timeStyle: "short" });
}

export function formatDay(value: unknown): string {
  const raw = String(value ?? "");
  if (!raw) return "";
  const d = new Date(raw);
  if (Number.isNaN(d.getTime())) return raw;
  return d.toLocaleDateString("en-UG", { dateStyle: "medium" });
}
