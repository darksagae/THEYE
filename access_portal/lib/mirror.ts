/**
 * How one table a till describes becomes one table in its company's database.
 *
 * This is a port of `shared/theye_pos/lib/src/cloud_mirror.dart`, moved to the
 * server because the till no longer speaks SQL to Postgres. It posts the shape
 * it reads from `PRAGMA table_info` and nothing else; every decision that can
 * be got wrong — which columns form the key, what the DDL says, whether the
 * table may leave the premises at all — is made here, once, where a bad client
 * build cannot route around it.
 *
 * That last point is the reason the credential and allowlist checks are
 * duplicated rather than moved: the till still refuses to send these tables,
 * and the server still refuses to store them. Either check alone is one
 * mistaken build away from being the only one.
 */

/** Where a mirrored table's key came from. */
export type MirrorKey =
  /** The table declares a PRIMARY KEY. Rows upsert on (site, key...). */
  | "declared"
  /**
   * It does not — a view, or a table nobody gave a key. There is no honest way
   * to upsert those, so the site's rows are replaced wholesale on each push.
   */
  | "snapshot";

/**
 * The column the mirror adds to every cloud table to say which till, campus or
 * block of flats a row came from.
 *
 * "Branch" is a till word and "site" reads better for a school — but this name
 * is already in the portal's schema notes and in the only branch-aware reader
 * there is, so the abstraction says site and the column stays `branch`.
 */
export const SITE_COLUMN = "branch";

/**
 * Column names that mean a table holds credentials, whatever it is called.
 *
 * The allowlist is the first line: a person writes down what leaves the
 * premises. This is the second, and it exists because of one specific
 * landmine — `produce_system` has a table called `accounts` holding `username`,
 * `password_hash` and `password_plain`. It is the staff table under a name that
 * collides with the chart of accounts, and `accounts` is a name that belongs on
 * any reasonable allowlist. Somebody would have added it, correctly, and
 * uploaded plaintext staff passwords.
 *
 * Matched exactly rather than by substring, so `token_state` — a status, not a
 * token — does not trip it.
 */
export const CREDENTIAL_COLUMNS: ReadonlySet<string> = new Set([
  "password",
  "password_hash",
  "password_plain",
  "passwd",
  "token",
  "access_token",
  "refresh_token",
  "api_key",
  "apikey",
  "secret",
  "client_secret",
  "private_key",
]);

/** One row of `PRAGMA table_info`, as the till reports it. */
export interface ColumnInfo {
  name: string;
  /** The SQLite declared type, whose affinity decides the Postgres type. */
  type: string;
  /** 0 for a plain column; 1-based position within the primary key. */
  pk: number;
}

/** A table the till is offering to mirror, and its shape. */
export interface TableShape {
  table: string;
  columns: ColumnInfo[];
  /**
   * Rows are only ever inserted, never updated — the promise that lets a push
   * resume from the highest key already sent. It is a promise about the
   * product's code, so it is opt-in per table rather than inferred.
   */
  appendOnly?: boolean;
}

/** Raised when a table may not be mirrored at all. Never a 500. */
export class MirrorRefused extends Error {}

function quote(ident: string): string {
  return `"${ident.replaceAll('"', '""')}"`;
}

function pgType(sqlType: string): string {
  const t = (sqlType ?? "").toUpperCase();
  if (t.includes("INT")) return "BIGINT";
  if (t.includes("REAL") || t.includes("FLOA") || t.includes("DOUB")) {
    return "DOUBLE PRECISION";
  }
  return "TEXT";
}

/**
 * Postgres refuses a statement with more than 65535 bound parameters, and a
 * wide table hits that sooner than a narrow one. 500 rows is well inside it for
 * anything realistic and keeps a single failed batch small.
 */
const MAX_ROWS_PER_STATEMENT = 500;

/** The plan for mirroring one table. */
export class TableMirror {
  readonly table: string;
  readonly siteColumn: string;
  readonly columns: string[];
  readonly types: Record<string, string>;
  /** Empty when `keySource` is "snapshot". */
  readonly keyColumns: string[];
  readonly keySource: MirrorKey;
  readonly appendOnly: boolean;

  private constructor(init: {
    table: string;
    siteColumn: string;
    columns: string[];
    types: Record<string, string>;
    keyColumns: string[];
    keySource: MirrorKey;
    appendOnly: boolean;
  }) {
    this.table = init.table;
    this.siteColumn = init.siteColumn;
    this.columns = init.columns;
    this.types = init.types;
    this.keyColumns = init.keyColumns;
    this.keySource = init.keySource;
    this.appendOnly = init.appendOnly;
  }

  /**
   * Reads the plan off the shape the till posted.
   *
   * Throws `MirrorRefused` on an empty column list, which means the till named
   * a table it does not have — a mistake worth hearing about rather than a
   * table that quietly never syncs.
   */
  static fromShape(
    shape: TableShape,
    siteColumn: string = SITE_COLUMN,
  ): TableMirror {
    const info = shape.columns ?? [];
    if (info.length === 0) {
      throw new MirrorRefused(`No such table or view: ${shape.table}`);
    }

    const columns = info.map((c) => c.name);
    if (columns.includes(siteColumn)) {
      // The mirror adds this column itself, so a local table already using the
      // name would end up with two of them — or, worse, with the local values
      // silently overwritten by the site id.
      throw new MirrorRefused(
        `${shape.table} already has a "${siteColumn}" column; ` +
          `the mirror needs that name`,
      );
    }

    const leaking = columns.filter((c) => CREDENTIAL_COLUMNS.has(c));
    if (leaking.length > 0) {
      throw new MirrorRefused(
        `Refusing to mirror ${shape.table}: it has ${leaking.join(", ")}. ` +
          `A table holding credentials does not leave the premises, whatever ` +
          `it is called.`,
      );
    }

    const types: Record<string, string> = {};
    for (const c of info) types[c.name] = pgType(c.type);

    // Every key column, in the order the table declares them.
    //
    // The version that shipped took the first key column only. On a composite
    // key that made the conflict target a fragment of the real key, so N rows
    // sharing that fragment collapsed into one — `student_subjects` would land
    // one row per student, and nothing would say so.
    const declared = info
      .filter((c) => (c.pk ?? 0) > 0)
      .sort((a, b) => a.pk - b.pk);

    return new TableMirror({
      table: shape.table,
      siteColumn,
      columns,
      types,
      keyColumns: declared.map((c) => c.name),
      keySource: declared.length === 0 ? "snapshot" : "declared",
      appendOnly: shape.appendOnly === true,
    });
  }

  /**
   * Whether this table can be pushed incrementally.
   *
   * Needs the product's promise that rows are never updated *and* a single
   * integer key to count from. Both, or the watermark would skip an edit.
   */
  get canResume(): boolean {
    return (
      this.appendOnly &&
      this.keySource === "declared" &&
      this.keyColumns.length === 1 &&
      this.types[this.keyColumns[0]] === "BIGINT"
    );
  }

  /** The single integer key column, when `canResume`. */
  get resumeColumn(): string {
    return this.keyColumns[0];
  }

  /**
   * The table as it should exist in the cloud, if it does not yet.
   *
   * A snapshot table gets no primary key at all. Postgres will not accept a
   * nullable column in one and a view's columns are all nullable, so the choice
   * is between a key that cannot be declared and no key — and no key is the
   * honest one. Nothing upserts against it; `deleteSite` clears the site's rows
   * first instead.
   */
  createTable(): string {
    const defs = [
      ...this.columns.map((c) => `${quote(c)} ${this.types[c]}`),
      `${quote(this.siteColumn)} TEXT NOT NULL DEFAULT 'main'`,
    ];
    const key =
      this.keySource === "declared"
        ? `, PRIMARY KEY (${[this.siteColumn, ...this.keyColumns]
            .map(quote)
            .join(", ")})`
        : "";
    return `CREATE TABLE IF NOT EXISTS ${quote(this.table)} (${defs.join(
      ", ",
    )}${key})`;
  }

  /**
   * Columns this table has locally that the cloud copy is missing.
   *
   * Without this the mirror only ever ran `CREATE TABLE IF NOT EXISTS`, so a
   * column added in a schema bump never reached a cloud table created before
   * it — and because the insert names every local column, *every subsequent
   * push failed for ever*.
   *
   * `existing` is what `information_schema.columns` reports. Postgres
   * lower-cases an unquoted identifier, and these are always quoted on
   * creation, so the comparison is exact.
   */
  addMissingColumns(existing: ReadonlySet<string>): string[] {
    const out: string[] = [];
    for (const c of this.columns) {
      if (!existing.has(c)) {
        out.push(
          `ALTER TABLE ${quote(this.table)} ADD COLUMN ${quote(c)} ` +
            `${this.types[c]}`,
        );
      }
    }
    if (!existing.has(this.siteColumn)) {
      out.push(
        `ALTER TABLE ${quote(this.table)} ADD COLUMN ` +
          `${quote(this.siteColumn)} TEXT NOT NULL DEFAULT 'main'`,
      );
    }
    return out;
  }

  /** Clears one site's rows. Snapshot tables only. */
  deleteSite(): string {
    return `DELETE FROM ${quote(this.table)} WHERE ${quote(
      this.siteColumn,
    )} = $1`;
  }

  get rowsPerStatement(): number {
    const perRow = this.columns.length + 1;
    const byLimit = Math.floor(65535 / perRow);
    return byLimit < MAX_ROWS_PER_STATEMENT ? byLimit : MAX_ROWS_PER_STATEMENT;
  }

  /**
   * One multi-row INSERT for `rowCount` rows.
   *
   * The version that shipped sent one round trip per row inside a transaction,
   * which is fine for a hundred products and not fine for a school's attendance
   * table. Same statement, same semantics, two orders of magnitude fewer round
   * trips.
   */
  upsert(rowCount: number): string {
    if (rowCount < 1) throw new MirrorRefused("Nothing to insert");
    const all = [this.siteColumn, ...this.columns];
    const tuples: string[] = [];
    for (let r = 0; r < rowCount; r++) {
      const holes: string[] = [];
      for (let c = 0; c < all.length; c++) {
        holes.push(`$${r * all.length + c + 1}`);
      }
      tuples.push(`(${holes.join(", ")})`);
    }
    let sql =
      `INSERT INTO ${quote(this.table)} (${all.map(quote).join(", ")}) ` +
      `VALUES ${tuples.join(", ")}`;

    if (this.keySource === "snapshot") {
      // The site's rows were deleted in the same transaction, so there is
      // nothing to conflict with.
      return sql;
    }

    const target = [this.siteColumn, ...this.keyColumns].map(quote).join(", ");
    const updates = this.columns
      .filter((c) => !this.keyColumns.includes(c))
      .map((c) => `${quote(c)} = EXCLUDED.${quote(c)}`);
    sql +=
      updates.length === 0
        ? ` ON CONFLICT (${target}) DO NOTHING`
        : ` ON CONFLICT (${target}) DO UPDATE SET ${updates.join(", ")}`;
    return sql;
  }

  /** Values for `upsert`, flattened in the order the placeholders expect. */
  bind(site: string, rows: Record<string, unknown>[]): unknown[] {
    const out: unknown[] = [];
    for (const row of rows) {
      out.push(site);
      for (const c of this.columns) out.push(row[c] ?? null);
    }
    return out;
  }
}
