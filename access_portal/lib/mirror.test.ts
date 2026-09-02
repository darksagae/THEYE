/**
 * The mirror's decisions, ported case for case from
 * `shared/theye_pos/test/cloud_mirror_test.dart`.
 *
 * Every case here is one the shipped sync got wrong or could not see, and each
 * fails silently in production: a collapsed composite key looks like a table
 * that simply has fewer rows, DDL naming a column that does not exist looks
 * like an outage, and a missing column makes every push after a schema bump
 * fail with an error nobody is watching for.
 *
 * The Dart original reads its shapes off a real SQLite database. This one is
 * handed the same shapes as literals, because that is now exactly what arrives
 * over the wire — the server never sees the database, only what the till says
 * about it, so testing against what it is told is testing the real input.
 */

import assert from "node:assert/strict";
import { test } from "node:test";

import {
  CREDENTIAL_COLUMNS,
  MirrorRefused,
  TableMirror,
  type ColumnInfo,
  type TableShape,
} from "./mirror.ts";

/** `PRAGMA table_info` shorthand: name, declared type, key position. */
const col = (name: string, type = "TEXT", pk = 0): ColumnInfo => ({
  name,
  type,
  pk,
});

const mirror = (
  table: string,
  columns: ColumnInfo[],
  appendOnly = false,
): TableMirror =>
  TableMirror.fromShape({ table, columns, appendOnly } satisfies TableShape);

// ---------------------------------------------------------------- the key

test("a single integer primary key upserts on (branch, id)", () => {
  const m = mirror("sales", [col("id", "INTEGER", 1), col("total", "REAL")]);

  assert.equal(m.keySource, "declared");
  assert.deepEqual(m.keyColumns, ["id"]);
  assert.match(m.createTable(), /PRIMARY KEY \("branch", "id"\)/);
  assert.match(m.upsert(1), /ON CONFLICT \("branch", "id"\)/);
});

test("a composite key keeps every column, in declared order", () => {
  // social_manager.target_media and secondary_manager.student_subjects are this
  // shape. The shipped sync took the FIRST key column only, so N rows sharing
  // it landed as one — silently.
  const m = mirror("student_subjects", [
    col("student_id", "INTEGER", 1),
    col("subject_id", "INTEGER", 2),
  ]);

  assert.deepEqual(m.keyColumns, ["student_id", "subject_id"]);
  assert.match(
    m.createTable(),
    /PRIMARY KEY \("branch", "student_id", "subject_id"\)/,
  );
  assert.match(
    m.upsert(1),
    /ON CONFLICT \("branch", "student_id", "subject_id"\)/,
  );
});

test("key order follows the declaration, not the column order", () => {
  const m = mirror("pairing", [
    col("a", "TEXT", 2),
    col("b", "TEXT", 1),
    col("c"),
  ]);
  assert.deepEqual(m.keyColumns, ["b", "a"]);
});

test("a keyless table becomes a snapshot rather than a guess", () => {
  // property_manager has a view in its schema. PRAGMA table_info reports pk = 0
  // for every column of one, and the shipped code fell back to a column
  // literally named "id" — which a view need not have, so the DDL named a
  // column that did not exist.
  const m = mirror("active_leases", [col("rent", "REAL"), col("active", "INTEGER")]);

  assert.equal(m.keySource, "snapshot");
  assert.deepEqual(m.keyColumns, []);
  assert.doesNotMatch(m.createTable(), /PRIMARY KEY/);
  assert.doesNotMatch(m.createTable(), /"id"/);
  assert.doesNotMatch(m.upsert(1), /ON CONFLICT/);
  assert.equal(
    m.deleteSite(),
    'DELETE FROM "active_leases" WHERE "branch" = $1',
  );
});

test("a table with no key at all is a snapshot too", () => {
  const m = mirror("readings", [col("at"), col("value", "REAL")]);
  assert.equal(m.keySource, "snapshot");
});

test("a key-only table conflicts to DO NOTHING", () => {
  const m = mirror("tag", [col("a", "TEXT", 1), col("b", "TEXT", 2)]);
  assert.match(m.upsert(1), /DO NOTHING$/);
});

// ---------------------------------------------------------------- refusals

test("a table that is not there is refused, not silently skipped", () => {
  assert.throws(() => mirror("nope", []), MirrorRefused);
});

test("a local column called branch is refused", () => {
  // Otherwise the mirror's own column and the product's would collide, and the
  // site id would overwrite the product's values.
  assert.throws(
    () => mirror("visits", [col("id", "INTEGER", 1), col("branch")]),
    MirrorRefused,
  );
});

// ------------------------------ credentials never leave the premises

test("a staff table named accounts is refused", () => {
  // produce_system really does have this. `accounts` belongs on any reasonable
  // allowlist — it is the chart of accounts in every other product — so
  // somebody would have added it, correctly, and uploaded plaintext staff
  // passwords on the first sync.
  assert.throws(
    () =>
      mirror("accounts", [
        col("id", "INTEGER", 1),
        col("username"),
        col("password_hash"),
        col("password_plain"),
        col("role"),
      ]),
    (e: unknown) =>
      e instanceof MirrorRefused && /password_hash/.test(e.message),
  );
});

test("the real chart of accounts is fine", () => {
  const m = mirror("accounts", [
    col("code", "TEXT", 1),
    col("name"),
    col("kind"),
  ]);
  assert.deepEqual(m.keyColumns, ["code"]);
});

test("staff itself is refused", () => {
  assert.throws(
    () =>
      mirror("staff", [
        col("id", "INTEGER", 1),
        col("username"),
        col("password_hash"),
      ]),
    MirrorRefused,
  );
});

test("token_state is a status, not a token", () => {
  // social_manager.channels. It is excluded by the allowlist rather than by
  // this check, and a substring match here would have been a false positive
  // that hid that distinction.
  const m = mirror("channels", [
    col("id", "INTEGER", 1),
    col("platform"),
    col("token_state"),
  ]);
  assert.ok(m.columns.includes("token_state"));
});

test("an api key column is refused whatever the table is called", () => {
  assert.throws(
    () => mirror("settings_", [col("id", "INTEGER", 1), col("api_key")]),
    MirrorRefused,
  );
});

test("the credential list is matched exactly, never by substring", () => {
  for (const name of CREDENTIAL_COLUMNS) {
    assert.throws(
      () => mirror("t", [col("id", "INTEGER", 1), col(name)]),
      MirrorRefused,
      `${name} should be refused`,
    );
    // The same word with a suffix is a different column and must pass.
    assert.doesNotThrow(() =>
      mirror("t", [col("id", "INTEGER", 1), col(`${name}_state`)]),
    );
  }
});

// ---------------------------------------------------------------- types

test("SQLite affinity maps onto Postgres", () => {
  const m = mirror("mix", [
    col("id", "INTEGER", 1),
    col("qty", "INT"),
    col("price", "REAL"),
    col("weight", "DOUBLE"),
    col("ratio", "FLOAT"),
    col("name", "TEXT"),
    col("note", "VARCHAR(40)"),
    col("blob_ish", "BLOB"),
  ]);
  assert.equal(m.types.id, "BIGINT");
  assert.equal(m.types.qty, "BIGINT");
  assert.equal(m.types.price, "DOUBLE PRECISION");
  assert.equal(m.types.weight, "DOUBLE PRECISION");
  assert.equal(m.types.ratio, "DOUBLE PRECISION");
  assert.equal(m.types.name, "TEXT");
  assert.equal(m.types.note, "TEXT");
  assert.equal(m.types.blob_ish, "TEXT");
});

// ---------------------------------------------------------- schema migration

test("a column added in a later version reaches an older cloud table", () => {
  // The whole failure this fixes: CREATE TABLE IF NOT EXISTS does nothing to a
  // table that already exists, so v2's new column never appeared and every
  // insert after the bump failed for ever.
  const m = mirror("shifts", [
    col("id", "INTEGER", 1),
    col("username"),
    col("login_at"),
    col("logout_at"),
  ]);

  assert.deepEqual(
    m.addMissingColumns(new Set(["id", "username", "login_at", "branch"])),
    ['ALTER TABLE "shifts" ADD COLUMN "logout_at" TEXT'],
  );
});

test("the site column is added to a table that predates it", () => {
  const m = mirror("expenses", [col("id", "INTEGER", 1)]);
  assert.deepEqual(m.addMissingColumns(new Set(["id"])), [
    'ALTER TABLE "expenses" ADD COLUMN "branch" TEXT NOT NULL DEFAULT \'main\'',
  ]);
});

test("nothing to do when the cloud copy is current", () => {
  const m = mirror("expenses", [col("id", "INTEGER", 1), col("x")]);
  assert.deepEqual(m.addMissingColumns(new Set(["id", "x", "branch"])), []);
});

// ---------------------------------------------------------------- batching

test("one statement carries many rows", () => {
  const m = mirror("t", [col("id", "INTEGER", 1), col("a")]);
  const sql = m.upsert(3);

  assert.ok(sql.includes("VALUES ($1, $2, $3), ($4, $5, $6), ($7, $8, $9)"));
  assert.ok(sql.includes('INSERT INTO "t" ("branch", "id", "a")'));
});

test("bind flattens rows in placeholder order", () => {
  const m = mirror("t", [col("id", "INTEGER", 1), col("a")]);
  assert.deepEqual(
    m.bind("nakawa", [
      { id: 1, a: "x" },
      { id: 2, a: "y" },
    ]),
    ["nakawa", 1, "x", "nakawa", 2, "y"],
  );
});

test("a missing value binds as null rather than undefined", () => {
  // node-postgres sends undefined as null anyway, but a hole in the array is
  // the kind of thing that silently shifts every later placeholder.
  const m = mirror("t", [col("id", "INTEGER", 1), col("a")]);
  assert.deepEqual(m.bind("main", [{ id: 1 }]), ["main", 1, null]);
});

test("a wide table batches fewer rows, to stay under 65535 params", () => {
  const columns = [col("id", "INTEGER", 1)];
  for (let i = 0; i < 200; i++) columns.push(col(`c${i}`));
  const m = mirror("wide", columns);

  assert.ok(m.rowsPerStatement * (m.columns.length + 1) <= 65535);
  assert.ok(m.rowsPerStatement < 500);
});

test("a narrow table is capped at 500 rather than 65535", () => {
  const m = mirror("t", [col("id", "INTEGER", 1)]);
  assert.equal(m.rowsPerStatement, 500);
});

test("an empty batch is refused rather than sent", () => {
  const m = mirror("t", [col("id", "INTEGER", 1)]);
  assert.throws(() => m.upsert(0), MirrorRefused);
});

// ---------------------------------------------------------------- resuming

test("an append-only table with one integer key can resume", () => {
  const m = mirror("audit_log", [col("id", "INTEGER", 1), col("at")], true);
  assert.equal(m.canResume, true);
  assert.equal(m.resumeColumn, "id");
});

test("a table nobody promised is append-only does not", () => {
  // shifts is updated on sign-out, so a watermark would skip that edit.
  const m = mirror("shifts", [col("id", "INTEGER", 1), col("logout_at")]);
  assert.equal(m.canResume, false);
});

test("a composite key cannot resume even when append-only", () => {
  const m = mirror(
    "post_media",
    [col("post_id", "INTEGER", 1), col("media_id", "INTEGER", 2)],
    true,
  );
  assert.equal(m.canResume, false);
});

test("a text key cannot resume", () => {
  const m = mirror("policy", [col("platform", "TEXT", 1)], true);
  assert.equal(m.canResume, false);
});

// ------------------------------------------------------------- identifiers

test("a table whose name needs quoting is quoted", () => {
  // restaurant_manager really does have a table called `tables_`, and a product
  // could reasonably have one called `order`.
  const m = mirror("order", [col("id", "INTEGER", 1)]);
  assert.ok(m.createTable().startsWith('CREATE TABLE IF NOT EXISTS "order" '));
  assert.ok(m.upsert(1).includes('INSERT INTO "order"'));
});

test("a name carrying a quote cannot break out of its identifier", () => {
  // Nothing in the estate is called this. The point is that the till chooses
  // these names and the server must not trust them.
  const m = mirror('ev"il', [col("id", "INTEGER", 1)]);
  assert.ok(m.createTable().includes('"ev""il"'));
});
