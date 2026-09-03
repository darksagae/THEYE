/// Shared shapes. Deliberately small: everything the worker knows about a post
/// arrived from the desktop, and everything it knows about a platform came
/// back from Meta.

/** Where a job has got to. The ladder is documented in `jobs.ts`. */
export type JobState =
  | 'queued'
  | 'container'
  | 'publishing'
  | 'unknown'
  | 'sent'
  | 'failed'
  | 'abandoned'
  | 'cancelled';

export type Platform = 'facebook' | 'instagram';

export interface JobRow {
  id: string;
  target_id: number;
  channel_id: string;
  caption: string;
  media_ids: string;
  scheduled_for: string;
  state: JobState;
  attempts: number;
  next_attempt_at: string | null;
  lease_until: string | null;
  container_id: string;
  container_polls: number;
  reconcile_polls: number;
  external_post_id: string;
  attempted_at: string | null;
  last_error: string;
  created_at: string;
  finished_at: string | null;
  idempotency_key: string;
}

export interface ChannelRow {
  id: string;
  platform: Platform;
  auth_path: 'instagram_login' | 'facebook_login';
  external_id: string;
  handle: string;
  display_name: string;
  access_token: string;
  parent_token: string;
  issued_at: string;
  expires_at: string | null;
  last_refreshed: string | null;
  state: 'connected' | 'expiring' | 'dead';
  last_error: string;
}

/**
 * What came back from Meta, and — the part that matters — whether we know it.
 *
 * `refused` means Meta answered and said no. Nothing was published, and trying
 * again later is safe.
 *
 * `unknown` means we do not know. A timeout, a 5xx, a dropped connection, or a
 * 200 whose body would not parse. The call may have succeeded. **Retrying an
 * `unknown` publish is how a client gets the same thing posted twice**, so the
 * state machine never does; see `jobs.ts`.
 *
 * Keeping these apart in the type, rather than as a boolean and a comment, is
 * what stops the distinction being lost the first time somebody adds a call.
 */
export type MetaResult<T> =
  | { ok: true; value: T }
  | { ok: false; kind: 'refused' | 'unknown'; message: string };

export const refused = (message: string): MetaResult<never> => ({
  ok: false,
  kind: 'refused',
  message,
});

export const unknown = (message: string): MetaResult<never> => ({
  ok: false,
  kind: 'unknown',
  message,
});

/** Meta's own container status vocabulary, verbatim. */
export type ContainerStatus =
  | 'EXPIRED'
  | 'ERROR'
  | 'FINISHED'
  | 'IN_PROGRESS'
  | 'PUBLISHED';

/**
 * Everything the state machine needs from the outside world, as an interface
 * so the tests can supply a fake and never touch a network.
 *
 * The same shape serves both platforms; Facebook simply never has a container.
 */
export interface Publisher {
  /** Instagram step one. Cheap to repeat: an unpublished container expires. */
  createContainer(
    channel: ChannelRow,
    caption: string,
    mediaUrls: string[],
  ): Promise<MetaResult<{ containerId: string }>>;

  containerStatus(
    channel: ChannelRow,
    containerId: string,
  ): Promise<MetaResult<{ status: ContainerStatus }>>;

  /** Instagram step two. **Dangerous to repeat blindly.** */
  publishContainer(
    channel: ChannelRow,
    containerId: string,
  ): Promise<MetaResult<{ externalId: string }>>;

  /** Facebook, which has no container. **Dangerous to repeat blindly.** */
  publishDirect(
    channel: ChannelRow,
    caption: string,
    mediaUrls: string[],
  ): Promise<MetaResult<{ externalId: string }>>;

  /**
   * Read the account's own recent posts back and look for this caption.
   *
   * The escape hatch from `unknown`: rather than guessing whether a publish
   * landed, ask the platform.
   *
   * The answer is wrapped in `{ found }` rather than being a nullable id, and
   * that is not ceremony. "The platform says it is not there" and "the
   * platform could not be read" are opposite facts — one makes a retry safe,
   * the other makes it dangerous — and a bare `null` would let them collapse
   * into each other.
   */
  reconcile(
    channel: ChannelRow,
    caption: string,
    since: Date,
  ): Promise<MetaResult<{ found: { externalId: string } | null }>>;
}

export interface Clock {
  now(): Date;
}

export const systemClock: Clock = { now: () => new Date() };

export const iso = (d: Date): string => d.toISOString();
