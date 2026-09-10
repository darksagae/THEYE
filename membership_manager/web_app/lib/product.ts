/**
 * What makes this web Membership Manager's rather than one of the other twelve.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "membership_manager";
export const PRODUCT_NAME = "Membership Manager";
export const THEME = charcoal;

/**
 * The sidebar, mirroring the desktop's Front Desk, Members, Renewals, Books,
 * Settings and Audit.
 *
 * Front Desk is absent: it is where somebody is checked in at the door, and a
 * check-in made from a browser somewhere else is not a check-in. What that
 * screen *records* is here as Check-ins, read-only.
 *
 * The desktop's Retention tab is Renewals here — it answers the same question
 * (who is about to lapse) and there is no sense in two names for it on one
 * product.
 */
export const NAV: NavSection[] = [
  {
    items: [{ href: "/", label: "Dashboard", resource: "summary" }],
  },
  {
    heading: "Members",
    items: [
      { href: "/members", label: "Members", resource: "members" },
      { href: "/renewals", label: "Renewals", resource: "subscriptions" },
      { href: "/checkins", label: "Check-ins", resource: "check-ins" },
    ],
  },
  {
    heading: "Money",
    items: [
      { href: "/payments", label: "Payments", resource: "payments" },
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

/**
 * Whole days from today, negative once it is past.
 *
 * Compared on the calendar date rather than the instant: a subscription ending
 * at midnight tonight has one day left as far as anybody at the desk is
 * concerned, not fourteen hours.
 */
export function daysUntil(value: unknown): number | null {
  const raw = String(value ?? "");
  if (!raw) return null;
  const end = new Date(raw);
  if (Number.isNaN(end.getTime())) return null;
  const midnight = (d: Date) =>
    Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
  return Math.round((midnight(end) - midnight(new Date())) / 86_400_000);
}
