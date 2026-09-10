/**
 * What makes this web Campus Manager's rather than one of the other twelve.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "campus_manager";
export const PRODUCT_NAME = "Campus Manager";
export const THEME = charcoal;

/**
 * The sidebar, mirroring the desktop's Fees Desk, Students, Enrolment,
 * Results, Programmes, Books, Settings and Audit.
 *
 * Transcripts and Regulations are absent. A transcript is a document the
 * office prints under its own letterhead, and one generated here would be a
 * second version of a thing that must have exactly one. Regulations are the
 * rules the office applies when it prints them — a setting, not a record.
 */
export const NAV: NavSection[] = [
  {
    items: [{ href: "/", label: "Dashboard", resource: "summary" }],
  },
  {
    heading: "Students",
    items: [
      { href: "/students", label: "Students", resource: "students" },
      { href: "/enrolments", label: "Enrolment", resource: "enrolments" },
      { href: "/results", label: "Results", resource: "enrolments" },
      { href: "/programmes", label: "Programmes", resource: "programmes" },
    ],
  },
  {
    heading: "Money",
    items: [
      { href: "/fees", label: "Fees Desk", resource: "fees" },
      { href: "/books", label: "Books", resource: "books" },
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
