import { iso } from './types.js';

/**
 * The public media store.
 *
 * It exists for one reason: **Instagram will not accept bytes.** `image_url`
 * must be a URL Meta's own servers can fetch at the moment of the call, so
 * signed URLs with short lifetimes, anything behind authentication and anything
 * on the operator's own network all fail. R2 is the answer because its egress
 * is free, and Meta may fetch the same object more than once.
 *
 * Facebook would take bytes directly. It uses this too, because one path is
 * simpler to reason about than two.
 */

export interface UploadResult {
  id: string;
  key: string;
  url: string;
}

export async function upload(
  bucket: R2Bucket,
  db: D1Database,
  file: { name: string; contentType: string; body: ArrayBuffer },
  publicBase: string,
  now: Date,
): Promise<UploadResult> {
  const id = crypto.randomUUID();
  // The id is in the key, so two files called `photo.jpg` never collide — the
  // same rule the desktop's MediaStore follows, for the same reason.
  const key = `${id}/${sanitise(file.name)}`;

  await bucket.put(key, file.body, {
    httpMetadata: { contentType: file.contentType },
  });

  await db
    .prepare(
      `INSERT INTO media (id, key, filename, content_type, bytes, uploaded_at)
       VALUES (?, ?, ?, ?, ?, ?)`,
    )
    .bind(id, key, file.name, file.contentType, file.body.byteLength, iso(now))
    .run();

  return { id, key, url: `${publicBase.replace(/\/+$/, '')}/${key}` };
}

/**
 * Remove media nothing needs any more.
 *
 * Two conditions, both required. An object is deleted only when every job that
 * referenced it has finished **and** it is past the retention window — because
 * a job that ended in `unknown` may still be reconciled, and a reconcile can
 * end in a retry that needs the URL to still work.
 *
 * Runs on its own daily cron rather than the minute one: this walks the whole
 * bucket index, and doing that sixty times an hour to delete nothing would be
 * the most expensive thing the worker does.
 */
export async function sweep(
  bucket: R2Bucket,
  db: D1Database,
  retentionDays: number,
  now: Date,
): Promise<{ deleted: number }> {
  const cutoff = new Date(now.getTime() - retentionDays * 86_400_000);

  // Which media are still spoken for. Read as rows and intersected here rather
  // than as a subquery: `media_ids` is a comma-separated string, and taking it
  // apart in SQL means building JSON out of string concatenation, which is one
  // stray quote away from silently matching nothing and deleting everything.
  const live = await db
    .prepare(
      `SELECT media_ids FROM jobs
        WHERE state NOT IN ('sent', 'abandoned', 'cancelled')`,
    )
    .all<{ media_ids: string }>();

  const spokenFor = new Set<string>();
  for (const row of live.results ?? []) {
    for (const id of row.media_ids.split(',')) {
      const trimmed = id.trim();
      if (trimmed.length > 0) spokenFor.add(trimmed);
    }
  }

  const { results } = await db
    .prepare('SELECT id, key FROM media WHERE uploaded_at < ?')
    .bind(iso(cutoff))
    .all<{ id: string; key: string }>();

  let deleted = 0;
  for (const row of results ?? []) {
    if (spokenFor.has(row.id)) continue;
    await bucket.delete(row.key);
    await db.prepare('DELETE FROM media WHERE id = ?').bind(row.id).run();
    deleted++;
  }
  return { deleted };
}

/** Keep a filename to something that will survive being part of a URL. */
function sanitise(name: string): string {
  const cleaned = name.replace(/[^A-Za-z0-9._-]/g, '_').replace(/^\.+/, '');
  return cleaned.length > 0 ? cleaned.slice(0, 80) : 'file';
}
