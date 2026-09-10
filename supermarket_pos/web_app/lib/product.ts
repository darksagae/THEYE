/**
 * What makes this web Supermarket POS's rather than one of the other twelve.
 *
 * Everything else — sign-in, the portal client, the glass, the shell, the
 * sidebar rule — comes from `@theye/web-core`. This file is the whole of the
 * difference.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "supermarket_pos";
export const PRODUCT_NAME = "Supermarket POS";
export const THEME = charcoal;

/**
 * The sidebar, mirroring `lib/screens/home_screen.dart` including its manager
 * gate: a cashier sees what they see at the counter, and a manager sees the
 * rest.
 *
 * Two rules produce that. The portal refuses a universal set outright — books,
 * journal, expenses, audit — so those stay shut whoever types the URL.
 * `managerOnly` adds this product's own narrowing, which cannot live in the
 * portal because a produce clerk is meant to see the stock list.
 *
 * POS Terminal is deliberately absent: ringing up a sale belongs at the
 * machine holding the drawer, the printer and the stock it is about to
 * decrement.
 */
export const NAV: NavSection[] = [
  {
    items: [
      { href: "/", label: "Dashboard", resource: "summary" },
      { href: "/sales", label: "Sales Ledger", resource: "sales" },
    ],
  },
  {
    heading: "The business",
    items: [
      { href: "/stats", label: "Manager Stats", resource: "books" },
      { href: "/books", label: "Books", resource: "books" },
      { href: "/expenses", label: "Expenses", resource: "expenses" },
      { href: "/loans", label: "Loans & Credit", resource: "loans", managerOnly: true },
    ],
  },
  {
    heading: "Stock",
    items: [
      { href: "/inventory", label: "Inventory", resource: "inventory", managerOnly: true },
      { href: "/stock", label: "Stock Moves", resource: "stock-moves", managerOnly: true },
    ],
  },
  {
    items: [
      { href: "/audit", label: "Audit Ledger", resource: "audit" },
      { href: "/settings", label: "Settings" },
    ],
  },
];

/**
 * Uganda shillings, whole, grouped. No decimals: the products do not take
 * them, and showing two would claim a precision the counter never has.
 */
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

/**
 * A date and time as somebody would read it, from whatever the sync stored.
 * An unparseable value is shown as it came: the raw string is at least a fact
 * about the record, where "Invalid Date" hides which row is the odd one.
 */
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
