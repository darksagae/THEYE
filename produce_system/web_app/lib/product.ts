/**
 * What makes this web Produce System's rather than one of the other twelve.
 *
 * This product keeps no journal, no chart of accounts and no till. Its whole
 * record is trucks and the bags weighed off them, which is why there is no
 * dashboard of takings here and no Books tab — a trial balance of nought
 * against nought would be a page pretending to be about money.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "produce_system";
export const PRODUCT_NAME = "Produce System";
export const THEME = charcoal;

/**
 * The sidebar, mirroring the desktop's Offloading, Onloading, Trucks and
 * Settings, plus the audit log every product keeps.
 *
 * Offloading and Onloading are not tables: they are `trucks` split by its
 * `kind` column. The portal serves them as separate resources for exactly that
 * reason — the control apps used to ask for them by name and get a 404.
 */
export const NAV: NavSection[] = [
  {
    items: [
      { href: "/", label: "Dashboard", resource: "trucks" },
      { href: "/offloading", label: "Offloading", resource: "offloading" },
      { href: "/onloading", label: "Onloading", resource: "onloading" },
      { href: "/trucks", label: "All trucks", resource: "trucks" },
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

/** Kilogrammes, to one place — the scale reads to a hundred grammes. */
export function formatKg(value: unknown): string {
  const n = Number(value ?? 0);
  if (!Number.isFinite(n)) return "—";
  return `${n.toLocaleString("en-UG", { maximumFractionDigits: 1 })} kg`;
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
