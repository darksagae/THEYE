/**
 * URL-safe company slug, also used as the dashboard identifier and as the
 * company's subdomain.
 *
 * Kept in its own module, away from `db.ts`, because `host.ts` needs it to
 * decide which company a request is addressed to — and that decision is a
 * security boundary that has no business importing a Postgres driver to make.
 */
export function slugify(value: string): string {
  return value
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 48);
}
