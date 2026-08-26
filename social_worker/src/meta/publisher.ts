import type {
  ChannelRow,
  ContainerStatus,
  MetaResult,
  Publisher,
} from '../types.js';
import { refused } from '../types.js';
import { asString, call, field } from './http.js';

export interface GraphConfig {
  /** e.g. `https://graph.facebook.com` — a var so the tests can redirect it. */
  host: string;
  /** Instagram Login talks to its own host. */
  instagramHost: string;
  /** e.g. `v25.0`. Pinned; see wrangler.toml for why. */
  version: string;
}

/**
 * Publishing to Facebook Pages and Instagram.
 *
 * The two are less alike than they look. Facebook takes one call. Instagram
 * takes two with a wait in between, will only accept JPEG, and — the fact that
 * shapes this whole product — **will not accept bytes**: `image_url` has to be
 * somewhere Meta's own servers can reach, which is what R2 is for.
 *
 * Which host a channel talks to depends on how it was connected, not on which
 * platform it is. An Instagram account connected through Instagram Login uses
 * `graph.instagram.com` and needs no Facebook Page at all; one connected the
 * old way through a Page uses `graph.facebook.com`. Both are supported because
 * a Ugandan client's Facebook Page has had no audience since 2021 and should
 * not be a prerequisite for posting to Instagram.
 */
export class MetaPublisher implements Publisher {
  constructor(private readonly config: GraphConfig) {}

  private base(channel: ChannelRow): string {
    const host =
      channel.auth_path === 'instagram_login'
        ? this.config.instagramHost
        : this.config.host;
    return `${host}/${this.config.version}`;
  }

  async createContainer(
    channel: ChannelRow,
    caption: string,
    mediaUrls: string[],
  ): Promise<MetaResult<{ containerId: string }>> {
    const first = mediaUrls[0];
    if (first === undefined) {
      return refused('Instagram will not accept a post with no media.');
    }
    // Carousels are a separate shape (children containers, then a parent) and a
    // separate limit — 50 a day rather than 100. Refusing clearly beats
    // silently posting only the first picture of the five somebody chose.
    if (mediaUrls.length > 1) {
      return refused(
        'This post has more than one image. Instagram carousels are not built ' +
          'yet — send them as separate posts for now.',
      );
    }

    const form = new URLSearchParams({
      image_url: first,
      caption,
      access_token: channel.access_token,
    });
    return call(
      `${this.base(channel)}/${channel.external_id}/media`,
      { method: 'POST', body: form },
      (body) => {
        const id = asString(field(body, 'id'));
        return id === null ? null : { containerId: id };
      },
    );
  }

  async containerStatus(
    channel: ChannelRow,
    containerId: string,
  ): Promise<MetaResult<{ status: ContainerStatus }>> {
    const query = new URLSearchParams({
      fields: 'status_code',
      access_token: channel.access_token,
    });
    return call(
      `${this.base(channel)}/${containerId}?${query}`,
      { method: 'GET' },
      (body) => {
        const status = asString(field(body, 'status_code'));
        return status === null
          ? null
          : { status: status as ContainerStatus };
      },
    );
  }

  async publishContainer(
    channel: ChannelRow,
    containerId: string,
  ): Promise<MetaResult<{ externalId: string }>> {
    const form = new URLSearchParams({
      creation_id: containerId,
      access_token: channel.access_token,
    });
    return call(
      `${this.base(channel)}/${channel.external_id}/media_publish`,
      { method: 'POST', body: form },
      (body) => {
        const id = asString(field(body, 'id'));
        return id === null ? null : { externalId: id };
      },
    );
  }

  /**
   * A Facebook Page post. `/photos` when there is a picture, `/feed` when there
   * is not.
   *
   * Facebook can schedule for itself, with `published=false` and
   * `scheduled_publish_time`. That is deliberately not used: the worker is the
   * scheduler, and two schedulers disagreeing about one queue is a class of bug
   * nobody can debug from the outside.
   */
  async publishDirect(
    channel: ChannelRow,
    caption: string,
    mediaUrls: string[],
  ): Promise<MetaResult<{ externalId: string }>> {
    const first = mediaUrls[0];
    const isPhoto = first !== undefined;
    const form = new URLSearchParams(
      isPhoto
        ? { url: first, caption, access_token: channel.access_token }
        : { message: caption, access_token: channel.access_token },
    );
    return call(
      `${this.base(channel)}/${channel.external_id}/${isPhoto ? 'photos' : 'feed'}`,
      { method: 'POST', body: form },
      (body) => {
        // A photo post answers with `post_id` alongside the photo's own `id`;
        // the post id is the one that identifies what a reader would see.
        const id =
          asString(field(body, 'post_id')) ?? asString(field(body, 'id'));
        return id === null ? null : { externalId: id };
      },
    );
  }

  /**
   * Read the account's own recent posts back and look for this caption.
   *
   * Called only after a publish whose outcome is unknown. It is the difference
   * between finding out and guessing, and guessing is how the same thing gets
   * posted twice.
   *
   * The match is on the caption's exact text rather than a fuzzy score: two
   * posts with the same caption in the same two-minute window is a case where
   * a false positive (skipping a post) is far cheaper than a false negative
   * (posting it again).
   */
  async reconcile(
    channel: ChannelRow,
    caption: string,
    since: Date,
  ): Promise<MetaResult<{ found: { externalId: string } | null }>> {
    const isInstagram = channel.platform === 'instagram';
    const query = new URLSearchParams({
      fields: isInstagram ? 'id,caption,timestamp' : 'id,message,created_time',
      // Meta wants `since` as a Unix timestamp. A minute of slack absorbs any
      // clock skew between here and Meta.
      since: String(Math.floor(since.getTime() / 1000) - 60),
      limit: '25',
      access_token: channel.access_token,
    });
    const edge = isInstagram ? 'media' : 'feed';

    return call(
      `${this.base(channel)}/${channel.external_id}/${edge}?${query}`,
      { method: 'GET' },
      (body) => {
        const data = field(body, 'data');
        if (!Array.isArray(data)) return null;
        const wanted = caption.trim();
        for (const entry of data) {
          const text = asString(field(entry, isInstagram ? 'caption' : 'message'));
          if (text !== null && text.trim() === wanted) {
            const id = asString(field(entry, 'id'));
            if (id !== null) return { found: { externalId: id } };
          }
        }
        // An empty list is an answer, not a failure: it says the post is not
        // there, which is what makes a retry safe.
        return { found: null };
      },
    );
  }
}
