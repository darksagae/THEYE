import type {
  ChannelRow,
  ContainerStatus,
  JobRow,
  MetaResult,
  Publisher,
} from '../src/types.js';
import { refused, unknown } from '../src/types.js';

export function job(over: Partial<JobRow> = {}): JobRow {
  return {
    id: 'job-1',
    target_id: 1,
    channel_id: 'chan-1',
    caption: 'Fresh beans in this morning.',
    media_ids: 'media-1',
    scheduled_for: '2026-08-26T06:00:00.000Z',
    state: 'queued',
    attempts: 0,
    next_attempt_at: null,
    lease_until: null,
    container_id: '',
    container_polls: 0,
    reconcile_polls: 0,
    external_post_id: '',
    attempted_at: null,
    last_error: '',
    created_at: '2026-08-25T09:00:00.000Z',
    finished_at: null,
    idempotency_key: 'key-1',
    ...over,
  };
}

export function channel(over: Partial<ChannelRow> = {}): ChannelRow {
  return {
    id: 'chan-1',
    platform: 'instagram',
    auth_path: 'instagram_login',
    external_id: '17841400000000000',
    handle: 'nakawacoffee',
    display_name: 'Nakawa Coffee House',
    access_token: 'IGQV-long-lived',
    parent_token: '',
    issued_at: '2026-07-01T00:00:00.000Z',
    expires_at: '2026-08-30T00:00:00.000Z',
    last_refreshed: null,
    state: 'connected',
    last_error: '',
    ...over,
  };
}

export const clockAt = (when: string) => ({ now: () => new Date(when) });

/**
 * A Publisher whose every answer is scripted.
 *
 * Each method reads the next entry from its queue, so a test can say "the
 * container is IN_PROGRESS three times and then FINISHED" and have that be
 * exactly what happens. Calls are recorded so a test can also assert on what
 * was sent — which is how "Instagram is handed the R2 URL, never a local path"
 * is checked.
 */
export class FakePublisher implements Publisher {
  containerResults: MetaResult<{ containerId: string }>[] = [];
  statusResults: MetaResult<{ status: ContainerStatus }>[] = [];
  publishResults: MetaResult<{ externalId: string }>[] = [];
  directResults: MetaResult<{ externalId: string }>[] = [];
  reconcileResults: MetaResult<{ found: { externalId: string } | null }>[] = [];

  calls: { method: string; args: unknown[] }[] = [];

  private take<T>(queue: MetaResult<T>[], method: string): MetaResult<T> {
    const next = queue.shift();
    if (next === undefined) {
      throw new Error(`FakePublisher.${method} was called more times than scripted`);
    }
    return next;
  }

  /** How many times a publishing call was made. The double-post counter. */
  get publishCalls(): number {
    return this.calls.filter(
      (c) => c.method === 'publishContainer' || c.method === 'publishDirect',
    ).length;
  }

  async createContainer(c: ChannelRow, caption: string, urls: string[]) {
    this.calls.push({ method: 'createContainer', args: [c.id, caption, urls] });
    return this.take(this.containerResults, 'createContainer');
  }

  async containerStatus(c: ChannelRow, id: string) {
    this.calls.push({ method: 'containerStatus', args: [c.id, id] });
    return this.take(this.statusResults, 'containerStatus');
  }

  async publishContainer(c: ChannelRow, id: string) {
    this.calls.push({ method: 'publishContainer', args: [c.id, id] });
    return this.take(this.publishResults, 'publishContainer');
  }

  async publishDirect(c: ChannelRow, caption: string, urls: string[]) {
    this.calls.push({ method: 'publishDirect', args: [c.id, caption, urls] });
    return this.take(this.directResults, 'publishDirect');
  }

  async reconcile(c: ChannelRow, caption: string, since: Date) {
    this.calls.push({ method: 'reconcile', args: [c.id, caption, since.toISOString()] });
    return this.take(this.reconcileResults, 'reconcile');
  }
}

export const ok = <T>(value: T): MetaResult<T> => ({ ok: true, value });
export const no = refused;
export const dunno = unknown;
