/**
 * What makes this web the school's rather than one of the other twelve.
 *
 * Everything else — sign-in, the portal client, the glass, the sidebar rule —
 * comes from `@theye/web-core`. This file is the whole of the difference, and
 * the fact that it is this short is the point of `web_core` existing.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "secondary_manager";
export const PRODUCT_NAME = "Secondary Manager";
export const THEME = charcoal;

/**
 * The sidebar, mirroring `secondary_manager/lib/screens/home.dart:44`.
 *
 * The school has no manager gate on its own screens the way the pharmacy
 * does — a bursar and a class teacher use the same app — so the only
 * narrowing is the portal's universal one: the books, the expenses and the
 * audit log, which are the school's money and its record of who did what.
 *
 * Marks entry, the register and the timetable are absent as *editors*: this
 * is the web copy, and a teacher marking a register here while another marks
 * it at the office would be two answers to one question. They are here to be
 * read.
 *
 * There is no Arrears tab, unlike the primary school's. Secondary charges its
 * fee items per **term**, not per class, so the portal's arrears query — which
 * sums `fee_items` for a pupil's class — does not describe this product. A tab
 * that quietly answered a different question would be worse than no tab.
 */
export const NAV: NavSection[] = [
  {
    items: [{ href: "/", label: "Dashboard", resource: "summary" }],
  },
  {
    heading: "Pupils",
    items: [
      { href: "/pupils", label: "Pupils", resource: "students" },
      { href: "/exams", label: "Exams", resource: "marks" },
      { href: "/teachers", label: "Teachers", resource: "teachers" },
      { href: "/attendance", label: "Attendance", resource: "attendance" },
      { href: "/timetable", label: "Timetable", resource: "timetable" },
    ],
  },
  {
    heading: "Money",
    items: [
      { href: "/fees", label: "Fee Desk", resource: "fees" },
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

/** A date with no time — a register is kept by the day, not the minute. */
export function formatDay(value: unknown): string {
  const raw = String(value ?? "");
  if (!raw) return "";
  const d = new Date(raw);
  if (Number.isNaN(d.getTime())) return raw;
  return d.toLocaleDateString("en-UG", { dateStyle: "medium" });
}
