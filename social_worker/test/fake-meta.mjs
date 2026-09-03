// A stand-in for Meta's Graph API, for the end-to-end run.
//
// There is no Meta app in this environment and no way to get one without a
// review queue, so this is what makes it possible to prove the worker actually
// publishes something rather than only that its unit tests pass. It answers
// the four calls the worker makes, in the shapes Meta documents.
//
//   node test/fake-meta.mjs [port]
//
// Behaviour is steered by the caption, so one server covers every path:
//   "...slow"    the container reports IN_PROGRESS twice before FINISHED
//   "...refuse"  the publish is refused with a Meta-shaped error
//   "...vanish"  the publish times out — the worker must reconcile, not retry
//
// It is deliberately dumb. Its job is to be a shape, not a simulator.

import { createServer } from 'node:http';

const port = Number(process.argv[2] ?? 8788);

const containers = new Map(); // id -> { caption, polls, published }
const posts = [];             // what has "gone live"
let next = 1000;

const send = (res, status, body) => {
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(JSON.stringify(body));
};

const error = (res, status, message, code = 100) =>
  send(res, status, { error: { message, code, type: 'OAuthException' } });

createServer((req, res) => {
  const url = new URL(req.url, `http://localhost:${port}`);
  let raw = '';
  req.on('data', (c) => (raw += c));
  req.on('end', () => {
    const form = new URLSearchParams(raw);
    const path = url.pathname;
    console.log(`[fake-meta] ${req.method} ${path}`);

    // POST /v25.0/{ig-id}/media — create a container
    if (req.method === 'POST' && path.endsWith('/media')) {
      const caption = form.get('caption') ?? '';
      const imageUrl = form.get('image_url') ?? '';
      // The one thing worth actually checking: Instagram is handed a URL its
      // own servers could fetch, never a path on somebody's PC.
      if (!imageUrl.startsWith('http')) {
        return error(res, 400, 'image_url must be a public URL.');
      }
      const id = `container-${next++}`;
      containers.set(id, { caption, polls: 0, published: false });
      return send(res, 200, { id });
    }

    // POST /v25.0/{ig-id}/media_publish
    if (req.method === 'POST' && path.endsWith('/media_publish')) {
      const container = containers.get(form.get('creation_id'));
      if (container === undefined) return error(res, 400, 'No such container.');
      const caption = container.caption;

      if (caption.includes('refuse')) {
        return error(res, 400, 'The media is a PNG. Instagram accepts JPEG only.');
      }
      if (caption.includes('vanish')) {
        // Published, but the caller never finds out. The exact shape the
        // reconcile path exists for.
        posts.push({ id: `ig-${next++}`, caption, at: Date.now() });
        console.log('[fake-meta] published, then dropped the connection');
        return res.destroy();
      }
      const id = `ig-${next++}`;
      posts.push({ id, caption, at: Date.now() });
      container.published = true;
      return send(res, 200, { id });
    }

    // POST /v25.0/{page-id}/photos or /feed
    if (req.method === 'POST' && (path.endsWith('/photos') || path.endsWith('/feed'))) {
      const caption = form.get('caption') ?? form.get('message') ?? '';
      const id = `fb-${next++}`;
      posts.push({ id, caption, at: Date.now() });
      return send(res, 200, { id, post_id: `page_${id}` });
    }

    // GET /v25.0/{ig-id}/media — the reconcile read-back
    if (req.method === 'GET' && path.endsWith('/media')) {
      return send(res, 200, {
        data: posts.map((p) => ({ id: p.id, caption: p.caption, timestamp: '' })),
      });
    }
    if (req.method === 'GET' && path.endsWith('/feed')) {
      return send(res, 200, {
        data: posts.map((p) => ({ id: p.id, message: p.caption, created_time: '' })),
      });
    }

    // GET /v25.0/{container-id}?fields=status_code
    if (req.method === 'GET' && url.searchParams.get('fields') === 'status_code') {
      const id = path.split('/').pop();
      const container = containers.get(id);
      if (container === undefined) return error(res, 400, 'No such container.');
      if (container.published) return send(res, 200, { status_code: 'PUBLISHED' });
      container.polls++;
      const slow = container.caption.includes('slow') && container.polls <= 2;
      return send(res, 200, { status_code: slow ? 'IN_PROGRESS' : 'FINISHED' });
    }

    return error(res, 404, `fake-meta has no route for ${path}`);
  });
}).listen(port, () => console.log(`[fake-meta] listening on ${port}`));
