/**
 * What makes this web the pharmacy's rather than one of the other twelve.
 *
 * Everything else — sign-in, the portal client, the glass, the sidebar rule —
 * comes from `@theye/web-core`. This file is the whole of the difference, and
 * it is deliberately small: when the other eleven follow, this is the file
 * that gets written thirteen times and nothing else should.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "pharma_pos";
export const PRODUCT_NAME = "Pharmacy POS";
export const THEME = charcoal;

/**
 * The sidebar, mirroring `pharma_pos/lib/screens/home_screen.dart:176`.
 *
 * Same screens, same order, same manager gate — a dispenser signing in here
 * sees exactly what they see at the counter, and a manager sees the rest.
 *
 * Two rules produce that, and they are different things. The portal refuses a
 * short universal set outright, so the books stay shut whoever types the URL.
 * `managerOnly` here adds the pharmacy's own narrowing — inventory, purchase
 * orders and credit — which cannot live in the portal because a produce yard
 * shows its clerk the stock list. That is the same split the desktop has,
 * where `_tabs` hides a screen that still exists.
 *
 * **POS Terminal is deliberately absent.** The web is where you look at the
 * business. Ringing up a sale belongs at the counter that holds the drawer,
 * the printer and the stock it is about to decrement.
 */
export const NAV: NavSection[] = [
  {
    items: [
      { href: "/", label: "Dashboard", resource: "summary" },
      { href: "/sales", label: "Sales Ledger", resource: "sales" },
      { href: "/drawer", label: "Cash Drawer", resource: "drawer" },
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
      {
        href: "/orders",
        label: "Purchase Orders",
        resource: "purchase-orders",
        managerOnly: true,
      },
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
 * Uganda shillings, whole, grouped.
 *
 * No decimals on purpose: the till does not take them and a page showing
 * "UGX 12,000.00" would be quietly claiming a precision the counter never has.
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

/** A count, grouped. */
export function formatCount(value: unknown): string {
  const n = Number(value ?? 0);
  return Number.isFinite(n) ? n.toLocaleString("en-UG") : "0";
}

/**
 * A date and time as somebody would read it, from whatever the sync stored.
 *
 * `at` arrives as ISO-8601 text or as a real timestamp depending on the
 * column, and an unparseable value is shown as it came rather than as
 * "Invalid Date" — the raw string is at least a fact about the record.
 */
export function formatWhen(value: unknown): string {
  const raw = String(value ?? "");
  if (!raw) return "";
  const d = new Date(raw);
  if (Number.isNaN(d.getTime())) return raw;
  return d.toLocaleString("en-UG", {
    dateStyle: "medium",
    timeStyle: "short",
  });
}
