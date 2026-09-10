/**
 * What makes this web Property Manager's rather than one of the other twelve.
 *
 * Everything else — sign-in, the portal client, the glass, the shell, the
 * sidebar rule — comes from `@theye/web-core`. This file is the whole of the
 * difference.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "property_manager";
export const PRODUCT_NAME = "Property Manager";
export const THEME = charcoal;

/**
 * The sidebar, mirroring the desktop's Rent Desk, Properties, Maintenance,
 * Books, Settings and Audit.
 *
 * The desktop's Late fees and Reports tabs are absent: late fee *rules* are a
 * setting, changed at the machine that applies them, and Reports is the Books
 * page here. Arrears is added, because the rent roll is the question this
 * product exists to answer and the desktop buries it inside Rent Desk.
 */
export const NAV: NavSection[] = [
  {
    items: [{ href: "/", label: "Dashboard", resource: "summary" }],
  },
  {
    heading: "Rent",
    items: [
      { href: "/rent", label: "Rent Desk", resource: "rent" },
      { href: "/arrears", label: "Arrears", resource: "charges" },
      { href: "/books", label: "Books", resource: "books" },
      { href: "/expenses", label: "Expenses", resource: "expenses" },
    ],
  },
  {
    heading: "The buildings",
    items: [
      { href: "/properties", label: "Properties", resource: "properties" },
      { href: "/maintenance", label: "Maintenance", resource: "maintenance" },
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
