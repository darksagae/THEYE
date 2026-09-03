/**
 * Giving a hybrid customer their own Neon project.
 *
 * One project per company, not one database inside a shared one. That is a
 * deliberate cost: provisioning takes an API call and a few seconds instead of
 * a `CREATE DATABASE`, and the portal has to store a credential per company.
 * What it buys is that a company's data sits in its own project with its own
 * billing and its own backups, and can be handed over or deleted whole.
 *
 * **This is optional at runtime.** With no `NEON_API_KEY` the portal falls
 * back to the shared-project shape, which is what every company created before
 * this used and what a development environment has. A missing key is a
 * configuration state, not a failure — but a key that is present and *wrong*
 * is a failure, and is reported rather than silently falling back, because
 * quietly putting a paying customer in the shared project is exactly the
 * mistake nobody would notice.
 */

const API = "https://console.neon.tech/api/v2";

export class NeonError extends Error {}

/** Whether per-company projects are configured at all. */
export function neonConfigured(): boolean {
  return !!process.env.NEON_API_KEY;
}

async function neonFetch(
  path: string,
  init: RequestInit = {},
): Promise<Record<string, unknown>> {
  const keyValue = process.env.NEON_API_KEY;
  if (!keyValue) throw new NeonError("NEON_API_KEY is not configured");

  const res = await fetch(`${API}${path}`, {
    ...init,
    headers: {
      ...(init.headers ?? {}),
      authorization: `Bearer ${keyValue}`,
      "content-type": "application/json",
      accept: "application/json",
    },
  });
  const body = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (!res.ok) {
    // Neon's own message, which says things like "project limit reached" —
    // the one thing whoever is watching a failed signup needs to read.
    const message =
      typeof body.message === "string" ? body.message : `Neon returned ${res.status}`;
    throw new NeonError(message);
  }
  return body;
}

export interface NeonProject {
  projectId: string;
  /** The pooled connection string, which is what a serverless portal wants. */
  connectionUri: string;
}

/**
 * Creates a project for one company and returns how to reach it.
 *
 * The region is `NEON_REGION` or Frankfurt — the closest of Neon's regions to
 * East Africa at the time of writing, and a wrong guess here is felt on every
 * query rather than once.
 *
 * The **pooled** URI is returned deliberately. The portal runs as serverless
 * functions that come and go; a direct connection string exhausts Postgres'
 * connection limit under exactly the load a busy shop produces.
 */
export async function createCompanyProject(
  slug: string,
): Promise<NeonProject> {
  const body = await neonFetch("/projects", {
    method: "POST",
    body: JSON.stringify({
      project: {
        name: `theye-${slug}`,
        region_id: process.env.NEON_REGION || "aws-eu-central-1",
      },
    }),
  });

  const project = body.project as { id?: string } | undefined;
  const uris = (body.connection_uris ?? []) as {
    connection_uri?: string;
    connection_parameters?: { pooler_host?: string };
  }[];

  const projectId = project?.id;
  if (!projectId) {
    throw new NeonError("Neon created a project without telling us its id");
  }

  // Prefer the pooled host. Neon returns the direct URI first; rewriting the
  // host is how you get the pooled one, and doing it here means no caller has
  // to remember.
  const direct = uris[0]?.connection_uri;
  if (!direct) {
    throw new NeonError("Neon created a project with no connection string");
  }
  const pooler = uris[0]?.connection_parameters?.pooler_host;
  let connectionUri = direct;
  if (pooler) {
    const url = new URL(direct);
    url.hostname = pooler;
    connectionUri = url.toString();
  }

  return { projectId, connectionUri };
}

/**
 * Deletes a company's project, and everything in it.
 *
 * Only ever called deliberately — there is no cleanup path that reaches this,
 * because a half-failed signup leaving an empty project costs pennies and a
 * bug that deletes the wrong one costs a customer their books.
 */
export async function deleteCompanyProject(projectId: string): Promise<void> {
  await neonFetch(`/projects/${encodeURIComponent(projectId)}`, {
    method: "DELETE",
  });
}
