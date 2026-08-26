import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';

// Loaded through `createRequire` rather than imported. `node:sqlite` is a Node
// built-in, but Vite strips the `node:` prefix during transform and then fails
// to resolve a package called `sqlite`. Requiring it at runtime steps around
// the bundler entirely.
const { DatabaseSync } = createRequire(import.meta.url)('node:sqlite') as {
  DatabaseSync: new (path: string) => DatabaseSyncLike;
};

interface DatabaseSyncLike {
  exec(sql: string): void;
  prepare(sql: string): {
    all(...args: unknown[]): unknown[];
    get(...args: unknown[]): unknown;
    run(...args: unknown[]): { changes: number | bigint };
  };
}

/**
 * A D1 binding backed by **real SQLite**, for tests.
 *
 * Real rather than hand-rolled on purpose. The single most important guarantee
 * in the worker — that two ticks racing for the same job produce one publish —
 * rests on what a conditional `UPDATE` reports in `changes`. A JavaScript fake
 * that returned 1 for the first caller and 0 for the second would be a test of
 * the fake, and would pass whether or not the real SQL was correct.
 *
 * D1 is SQLite, so `node:sqlite` gives the genuine semantics.
 */
export function fakeD1(schemaPath = 'src/schema.sql'): D1Database & { raw: DatabaseSyncLike } {
  const db = new DatabaseSync(':memory:');
  db.exec(readFileSync(schemaPath, 'utf8'));

  const prepare = (sql: string) => {
    let bound: unknown[] = [];
    const statement = {
      bind(...args: unknown[]) {
        bound = args.map((a) => (a === undefined ? null : a));
        return statement;
      },
      async all<T>() {
        const rows = db.prepare(sql).all(...bound) as T[];
        return { results: rows, success: true, meta: {} };
      },
      async first<T>() {
        const row = db.prepare(sql).get(...bound);
        return (row ?? null) as T | null;
      },
      async run() {
        const result = db.prepare(sql).run(...bound);
        return { success: true, meta: { changes: Number(result.changes) } };
      },
    };
    return statement;
  };

  return { prepare, raw: db } as unknown as D1Database & { raw: DatabaseSyncLike };
}

/** A minimal R2 bucket that keeps objects in a Map. */
export function fakeR2(): R2Bucket & { objects: Map<string, ArrayBuffer> } {
  const objects = new Map<string, ArrayBuffer>();
  return {
    objects,
    async put(key: string, body: ArrayBuffer) {
      objects.set(key, body);
      return {} as R2Object;
    },
    async delete(key: string) {
      objects.delete(key);
    },
  } as unknown as R2Bucket & { objects: Map<string, ArrayBuffer> };
}
