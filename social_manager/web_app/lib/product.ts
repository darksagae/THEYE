/**
 * What makes this web Social Manager's rather than one of the other twelve.
 *
 * This is the product furthest from a till: it takes no money, keeps no
 * journal and has no books. What it has instead is a queue and a record of
 * how things did, and the web is shaped around those.
 */

import { charcoal } from "@theye/web-core/palette";
import type { NavSection } from "@theye/web-core/nav";

export const PRODUCT = "social_manager";
export const PRODUCT_NAME = "Social Manager";
export const THEME = charcoal;

/**
 * The sidebar, mirroring the desktop's Dashboard, Calendar, Composer, Media,
 * Queue, Connections, Settings and Audit.
 *
 * Composer and Connections are absent. Composing here would put a second
 * drafting surface beside the one that owns the media files, and Connections
 * is where OAuth tokens are granted — `channels` is deliberately not in the
 * sync's allowlist for exactly that reason, so a Connections page could only
 * ever show nothing.
 *
 * There is no Books tab: this product posts no journal entries, and a Books
 * page would show a trial balance of nought against nought.
 */
export const NAV: NavSection[] = [
  {
    items: [
      { href: "/", label: "Dashboard", resource: "posts" },
      { href: "/posts", label: "Posts", resource: "posts" },
      { href: "/queue", label: "Queue", resource: "schedule" },
      { href: "/performance", label: "Performance", resource: "metrics" },
      { href: "/media", label: "Media", resource: "media" },
    ],
  },
  {
    items: [
      { href: "/audit", label: "Audit", resource: "audit" },
      { href: "/settings", label: "Settings" },
    ],
  },
];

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

/** Bytes as somebody would say them. */
export function formatBytes(value: unknown): string {
  const n = Number(value ?? 0);
  if (!Number.isFinite(n) || n <= 0) return "—";
  const units = ["B", "kB", "MB", "GB"];
  let i = 0;
  let v = n;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i += 1;
  }
  return `${v.toFixed(i === 0 ? 0 : 1)} ${units[i]}`;
}
