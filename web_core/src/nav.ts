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
  /**
   * Hidden from anybody but a manager, on this product's say-so.
   *
   * The portal already refuses a short universal set — the books, the journal,
   * expenses, the audit log, arrears — and that refusal is the boundary. This
   * is the layer above it: a pharmacy hides inventory and purchase orders from
   * a dispenser, and a produce yard does not, so the rule cannot live in the
   * portal without taking the stock list away from the clerk who needs it.
   *
   * Like the desktop's own `Session.isManager` gate, which builds the same
   * narrowing into `_tabs`, this decides what is *offered*, not what is
   * permitted. Anything genuinely off-limits is on the portal's list.
   */
  managerOnly?: boolean;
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
  role?: string,
): NavSection[] {
  const has = available ? new Set(available) : null;
  const manager = role === undefined || isManager(role);
  const out = sections
    .map((s) => ({
      ...s,
      items: s.items.filter(
        (i) =>
          (manager || !i.managerOnly) &&
          (!has || !i.resource || has.has(i.resource)),
      ),
    }))
    .filter((s) => s.items.length > 0);
  return out;
}

/** The desktop's `Session.isManager`, and the portal's, said once more here. */
export function isManager(role: string): boolean {
  return role === "manager" || role === "owner" || role === "admin";
}
