/**
 * What makes this web Restaurant Manager's rather than one of the other twelve.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "restaurant_manager";
export const PRODUCT_NAME = "Restaurant Manager";
export const THEME = charcoal;

/**
 * The sidebar, mirroring the desktop's Order Terminal, Kitchen, Menu, Books,
 * Settings and Audit.
 *
 * Order Terminal and Kitchen are absent, and for the same reason as the
 * pharmacy's POS: both are places where a thing *happens* in the room. A
 * ticket sent to the kitchen from a browser two miles away is a ticket nobody
 * is standing behind. What they record is here as Orders, read-only.
 */
export const NAV: NavSection[] = [
  {
    items: [
      { href: "/", label: "Dashboard", resource: "summary" },
      { href: "/orders", label: "Orders", resource: "orders" },
      { href: "/menu", label: "Menu", resource: "menu", managerOnly: true },
    ],
  },
  {
    heading: "The business",
    items: [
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

/** How long a ticket was open, in whole minutes. Null while it still is. */
export function minutesOpen(opened: unknown, closed: unknown): number | null {
  const a = new Date(String(opened ?? ""));
  const b = new Date(String(closed ?? ""));
  if (Number.isNaN(a.getTime()) || Number.isNaN(b.getTime())) return null;
  return Math.max(0, Math.round((b.getTime() - a.getTime()) / 60_000));
}
