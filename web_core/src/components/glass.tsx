/**
 * The pieces every product web is built from.
 *
 * Deliberately few, and deliberately dumb: they hold no state and fetch
 * nothing. Thirteen webs sharing a `GlassCard` is worth doing; thirteen webs
 * sharing a `SalesTable` that knows what a sale is would be the shared
 * component library that eventually fits nobody.
 */

import type { ReactNode } from "react";

export function GlassCard({
  title,
  note,
  children,
  className = "",
}: {
  title?: string;
  note?: string;
  children?: ReactNode;
  className?: string;
}) {
  return (
    <section className={`glass-card ${className}`.trim()}>
      {title ? <h2 className="glass-card__title">{title}</h2> : null}
      {note ? <p className="glass-card__note">{note}</p> : null}
      {children}
    </section>
  );
}

/**
 * One number, said plainly.
 *
 * `delta` carries its own direction rather than being inferred from a leading
 * minus: "down 4 returns" is good news and "up 4 returns" is not, and only the
 * caller knows which way round the number it is showing runs.
 */
export function GlassKpiCard({
  label,
  value,
  delta,
  direction,
}: {
  label: string;
  value: ReactNode;
  delta?: string;
  direction?: "up" | "down" | "flat";
}) {
  return (
    <article className="glass-kpi-card">
      <p className="glass-kpi-card__label">{label}</p>
      <p className="glass-kpi-card__value">{value}</p>
      {delta ? (
        <p className="glass-kpi-card__delta" data-direction={direction ?? "flat"}>
          {delta}
        </p>
      ) : null}
    </article>
  );
}

export function GlassGrid({ children }: { children: ReactNode }) {
  return <div className="glass-grid">{children}</div>;
}

export interface Column<Row> {
  key: string;
  header: string;
  /** Right-aligned and tabular. Money and counts, not reference numbers. */
  numeric?: boolean;
  cell: (row: Row) => ReactNode;
}

/**
 * A table that scrolls inside its own box.
 *
 * `empty` is required rather than optional because a records page with no
 * records is the state people actually hit first, and a table that renders as
 * a bare header row reads as broken.
 */
export function GlassTable<Row>({
  columns,
  rows,
  rowKey,
  empty,
}: {
  columns: Column<Row>[];
  rows: Row[];
  rowKey: (row: Row, index: number) => string;
  empty: string;
}) {
  if (rows.length === 0) {
    return <p className="glass-empty">{empty}</p>;
  }
  return (
    <div className="glass-table-wrap">
      <table className="glass-table">
        <thead>
          <tr>
            {columns.map((c) => (
              <th key={c.key} className={c.numeric ? "is-numeric" : undefined}>
                {c.header}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, i) => (
            <tr key={rowKey(row, i)}>
              {columns.map((c) => (
                <td key={c.key} className={c.numeric ? "is-numeric" : undefined}>
                  {c.cell(row)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

export function GlassChip({
  tone,
  children,
}: {
  tone?: "success" | "warning" | "error";
  children: ReactNode;
}) {
  return (
    <span className="glass-chip" data-tone={tone}>
      {children}
    </span>
  );
}

/** Says out loud that this session's work belongs to the visitor, not the machine. */
export function GuestBanner({ username }: { username: string }) {
  return (
    <p className="glass-guest-banner" role="status">
      Signed in as a guest — {username}. This machine&rsquo;s own records are
      not open, and nothing you do here is saved to it.
    </p>
  );
}
