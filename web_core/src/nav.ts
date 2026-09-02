/**
 * What a product web's sidebar offers, and the one rule that decides it.
 *
 * Plain TypeScript rather than part of `shell.tsx` because this is the half
 * worth testing — which tabs a person is shown is a permissions question
 * wearing a layout's clothes, and it should not need a renderer to check.
 */

export interface NavItem {
  /** The href, e.g. "/sales". */
  href: string;
  label: string;
  /**
   * The portal resource this screen reads, when it reads one.
   *
   * Given a `resources` list from the portal — which is already filtered by
   * the person's role and by the tables their company actually has — an item
   * naming a resource that is not in it is dropped. That is what keeps a
   * dispenser from being offered the books, and a school from being offered a
   * stock list, without either rule being written down twice.
   *
   * Omit it for a screen that reads nothing in particular, like settings.
   */
  resource?: string;
}

export interface NavSection {
  heading?: string;
  items: NavItem[];
}

/**
 * Drop every item this person cannot open, and every heading left with
 * nothing under it.
 *
 * The empty-section rule matters as much as the item rule: a dispenser shown
 * a "Manager" heading with a blank space beneath it reads a page that failed
 * to load, not a section that is not theirs.
 *
 * `null` — the catalogue has not arrived yet — hides nothing. Hiding on null
 * would blank the sidebar on every load and make the tabs appear to flicker in.
 */
export function visibleSections(
  sections: NavSection[],
  available: string[] | null,
): NavSection[] {
  if (!available) return sections;
  const has = new Set(available);
  return sections
    .map((s) => ({
      ...s,
      items: s.items.filter((i) => !i.resource || has.has(i.resource)),
    }))
    .filter((s) => s.items.length > 0);
}
