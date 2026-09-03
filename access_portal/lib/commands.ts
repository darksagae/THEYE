/**
 * What a person away from the counter is allowed to make a counter machine do.
 *
 * The webs and the control apps could only ever read. This is the other half:
 * a small, closed catalogue of instructions that go into `sync_commands` and
 * are carried out by the till on its next sync.
 *
 * ## Why a web write is a command and not an INSERT
 *
 * The cloud tables are a *mirror*. Every row in them was authored by a till,
 * keyed on `(branch, id)`, and re-sent with `ConflictAlgorithm.replace` — the
 * till's SQLite AUTOINCREMENT is what allocates the id. If the portal inserted
 * an expense of its own it would have to invent an id, and the next time that
 * till allocated the same number locally its push would overwrite the web's
 * row, or the web's row would overwrite the till's. Silently, and only for
 * companies busy enough to reach the same id twice.
 *
 * So the web does not write the row. It asks the machine that owns the id
 * space to write it, and the row comes back up the pipe it always came up.
 * The entry appears on the web after the round trip, which is the truth: it is
 * not in the books until the machine holding the books has it.
 *
 * ## Addressing
 *
 * Most commands name one machine. A command with `machine_id = NULL` is picked
 * up by *every* machine in the company, which is right for "re-send everything"
 * and catastrophic for "record this expense" — six counters would each write
 * their own copy and push all six. [SPECS] carries that distinction as
 * `broadcast`, and nothing but `resync` has it.
 */

import type { Sql } from "./db.ts";
import type { Claims } from "./auth.ts";

/** A refusal with a sentence worth showing to whoever asked. */
export class CommandRefused extends Error {
  readonly status: number;
  constructor(message: string, status = 400) {
    super(message);
    this.name = "CommandRefused";
    this.status = status;
  }
}

export interface CommandSpec {
  /** Only a manager, owner or admin may issue it. */
  managerOnly: boolean;
  /** May be addressed to the whole company rather than one machine. */
  broadcast: boolean;
  /**
   * A table the product must actually have for this to mean anything.
   *
   * Five of the twelve — the three schools, the produce yard and the social
   * manager — have no `expenses` table in their local schema at all. Without
   * this check the portal would queue the instruction happily, the till's
   * handler would throw `no such table: expenses`, and because a failed
   * handler is deliberately *not* acknowledged the same command would come
   * back on every sync for ever, with the error on the status card each time.
   *
   * Checked against the company's own mirror, not against a list of product
   * names: the mirror is what the machine actually pushed, which is the same
   * question asked one step closer to the answer.
   */
  requires?: string;
  /**
   * Validate what the caller sent and return the payload to store.
   *
   * `who` is the signed token. Anything identifying — who recorded it, when —
   * is taken from here and from the server clock, never from the body: a
   * caller that could name the operator could record spending as somebody
   * else, and one that could name the time could post it into a closed month.
   */
  prepare(input: Record<string, unknown>, who: Claims): Record<string, unknown>;
  /**
   * One line, for the list of what is still waiting to reach the counter.
   *
   * Deliberately without the figure. The portal serves thirteen products and
   * does not know a company's currency or how it groups digits; a description
   * carrying `40000` sat directly above a table reading `USh 40,000`, which is
   * the same number written two ways on one page. The amount travels beside
   * this instead, and the web formats it the way it formats every other.
   */
  describe(payload: Record<string, unknown>): string;
}

/** "a" or "an", so a refusal does not read as "Enter a amount". */
function article(word: string): string {
  return /^[aeiou]/i.test(word) ? "an" : "a";
}

/** Money, as a positive number of shillings with at most two decimals. */
function amount(value: unknown, field = "amount"): number {
  // An empty box is a different mistake from a wrong figure, and `Number("")`
  // is 0 — which would tell somebody who typed nothing that their amount must
  // be more than zero, and send them looking for a figure they never entered.
  const raw = String(value ?? "").trim();
  if (!raw) throw new CommandRefused(`Enter ${article(field)} ${field}.`);
  const n = Number(raw);
  if (!Number.isFinite(n)) {
    throw new CommandRefused(
      `That ${field} is not a number. Enter digits only, like 40000.`,
    );
  }
  if (n <= 0) throw new CommandRefused(`The ${field} must be more than zero.`);
  // Roughly a hundred billion shillings. Not a limit anybody meets honestly;
  // it exists so a slipped keyboard cannot post a figure that breaks every
  // total on every page until somebody finds it.
  if (n > 1e11) throw new CommandRefused(`That ${field} looks wrong.`);
  return Math.round(n * 100) / 100;
}

function text(value: unknown, field: string, max: number, required = true): string {
  const s = String(value ?? "").trim();
  if (!s && required) {
    throw new CommandRefused(`Enter ${article(field)} ${field}.`);
  }
  if (s.length > max) {
    throw new CommandRefused(`The ${field} is too long (${max} characters).`);
  }
  return s;
}

export const SPECS: Record<string, CommandSpec> = {
  /**
   * An expense, recorded from away from the counter.
   *
   * The one write every product can take, because `expenses` is in
   * `PosCoreSchema` and so exists in all thirteen local databases with these
   * exact columns.
   */
  record_expense: {
    // Reading `expenses` is manager-only at the portal, so writing one has to
    // be too. Letting a dispenser post an expense they could not then see
    // would be a hole into the books through the one door left open.
    managerOnly: true,
    broadcast: false,
    requires: "expenses",
    prepare(input, who) {
      return {
        description: text(input.description, "description", 200),
        category: text(input.category, "category", 60, false) || "general",
        amount: amount(input.amount),
        operator: who.sub,
        at: new Date().toISOString(),
      };
    },
    describe: (p) => `Expense: ${p.description}`,
  },

  /**
   * Re-send everything, ignoring the resume watermarks.
   *
   * The repair path the schema comment has promised since the queue was
   * written. Safe to broadcast and safe to repeat: every statement the sync
   * sends is an upsert, so a full push converges whatever state the cloud copy
   * was in.
   */
  resync: {
    managerOnly: true,
    broadcast: true,
    prepare: () => ({}),
    describe: () => "Re-send everything from this machine",
  },

  /**
   * Sign whoever is on the counter out.
   *
   * Addressed to one machine on purpose. Broadcasting it would end every open
   * shift in the company because somebody meant to close one till.
   */
  sign_out: {
    managerOnly: true,
    broadcast: false,
    prepare: (input) => ({
      reason: text(input.reason, "reason", 200, false),
    }),
    describe: (p) => (p.reason ? `Sign out: ${p.reason}` : "Sign out"),
  },
};

/** The desktop's `Session.isManager`, as the portal sees it. */
function isManager(role: string): boolean {
  return role === "manager" || role === "owner" || role === "admin";
}

export interface Queued {
  id: number;
  command: string;
  description: string;
  machineId: string | null;
  /** The figure, unformatted, when the instruction carries one. */
  amount?: number;
}

/**
 * A machine that can actually carry a command out, at the named site.
 *
 * The most recently seen one, because a site with two counters has two rows
 * and the command must go to exactly one of them. Picking the live one rather
 * than the lowest id means an instruction does not sit in the queue behind a
 * machine that was retired in March.
 */
export async function machineAtSite(
  sql: Sql,
  companyId: number,
  site: string,
): Promise<string | null> {
  const rows = (await sql(
    `SELECT machine_id FROM machines
      WHERE company_id = $1 AND site = $2 AND status = 'active'
      ORDER BY last_seen_at DESC NULLS LAST, bound_at DESC
      LIMIT 1`,
    [companyId, site],
  )) as { machine_id: string }[];
  return rows[0]?.machine_id ?? null;
}

/**
 * Validate an instruction and put it in the queue.
 *
 * `machineId` is resolved by the caller — either named outright or looked up
 * from a site with [machineAtSite]. A non-broadcast command with nothing to
 * address is refused rather than queued: a row nobody will ever collect looks
 * exactly like one that has been sent.
 */
export async function enqueue(
  sql: Sql,
  who: Claims,
  command: string,
  input: Record<string, unknown>,
  machineId: string | null,
  hasTable?: (table: string) => Promise<boolean>,
): Promise<Queued> {
  const spec = SPECS[command];
  if (!spec) {
    // Named rather than echoed back: `sync_users` is a real command the portal
    // issues to itself after a password reset, and it is not in this catalogue
    // precisely because nobody should be able to ask for it over HTTP.
    throw new CommandRefused(`There is no '${command}' instruction.`, 404);
  }
  if (spec.managerOnly && !isManager(who.role)) {
    throw new CommandRefused("That needs a manager's account.", 403);
  }
  if (!machineId && !spec.broadcast) {
    throw new CommandRefused(
      "No counter machine has synced from there yet, so there is nothing to " +
        "carry this to. Open the app on the machine once and try again.",
      409,
    );
  }

  if (spec.requires && hasTable && !(await hasTable(spec.requires))) {
    throw new CommandRefused(
      `This product does not keep ${spec.requires}, so there is nothing for ` +
        `that to be written into.`,
      409,
    );
  }

  const payload = spec.prepare(input, who);
  const rows = (await sql(
    `INSERT INTO sync_commands (company_id, machine_id, command, payload)
     VALUES ($1, $2, $3, $4::jsonb) RETURNING id`,
    [who.cid, machineId, command, JSON.stringify(payload)],
  )) as { id: number }[];

  return {
    id: Number(rows[0].id),
    command,
    description: spec.describe(payload),
    machineId,
    ...(typeof payload.amount === "number" ? { amount: payload.amount } : {}),
  };
}

/**
 * What has been asked for and not yet collected.
 *
 * The web shows this so an entry that has not reached the counter is visibly
 * *pending* rather than missing. Without it somebody records an expense, does
 * not see it in the list — because it is not in the mirror until the till has
 * written and pushed it — and records it again.
 */
export async function pending(
  sql: Sql,
  companyId: number,
): Promise<(Queued & { createdAt: string })[]> {
  const rows = (await sql(
    `SELECT id, machine_id, command, payload, created_at
       FROM sync_commands
      WHERE company_id = $1 AND delivered_at IS NULL
      ORDER BY id`,
    [companyId],
  )) as {
    id: number;
    machine_id: string | null;
    command: string;
    payload: Record<string, unknown>;
    created_at: string;
  }[];

  return rows.map((r) => {
    const payload = r.payload ?? {};
    return {
      id: Number(r.id),
      command: r.command,
      machineId: r.machine_id,
      createdAt: String(r.created_at),
      // A command the catalogue no longer knows still has to render. It was
      // valid when it was queued and it is still in the queue.
      description: SPECS[r.command]?.describe(payload) ?? r.command,
      ...(typeof payload.amount === "number" ? { amount: payload.amount } : {}),
    };
  });
}
