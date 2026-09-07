import { NextRequest, NextResponse } from "next/server";

/**
 * Receives notifications from installed THEYE products:
 *  - type "domain_registration": a company answered YES to website and wants
 *    their domain registered
 *  - type "custom_invoice_format": someone tapped the 7VoidLabs tile in the
 *    invoice-format gallery
 *  - type "cloud_provisioning": a company switched into Online or
 *    Offline+Online (from Company Profile, after setup, or during setup
 *    itself) and has no cloud database yet
 *
 * Delivery to the developer, in order of preference:
 *  1. DEVELOPER_WEBHOOK_URL (Slack/Discord/Telegram-style JSON webhook)
 *  2. RESEND_API_KEY + DEVELOPER_EMAIL (e-mail via Resend)
 *  3. Always logged, so requests are visible in Vercel logs even with no
 *     integrations configured.
 */

const ALLOWED_TYPES = new Set([
  "domain_registration",
  "custom_invoice_format",
  "cloud_provisioning",
]);

export async function POST(req: NextRequest) {
  let body: {
    type?: string;
    message?: string;
    company?: string;
    sentAt?: string;
  };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid JSON" }, { status: 400 });
  }

  const type = String(body.type ?? "");
  const message = String(body.message ?? "").slice(0, 4000);
  const company = String(body.company ?? "unknown").slice(0, 200);

  if (!ALLOWED_TYPES.has(type) || !message) {
    return NextResponse.json(
      { error: "type must be one of " + [...ALLOWED_TYPES].join(", ") },
      { status: 400 }
    );
  }

  const summary = `[THEYE ${type}] ${company}\n${message}`;
  console.log(summary);

  let delivered = false;

  const webhook = process.env.DEVELOPER_WEBHOOK_URL;
  if (webhook) {
    try {
      const res = await fetch(webhook, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ text: summary, content: summary }),
      });
      delivered = res.ok;
    } catch (e) {
      console.error("webhook delivery failed", e);
    }
  }

  const resendKey = process.env.RESEND_API_KEY;
  const devEmail = process.env.DEVELOPER_EMAIL || "support@7void.uk";
  if (!delivered && resendKey) {
    try {
      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${resendKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          from: "THEYE Store <notify@7void.uk>",
          to: [devEmail],
          subject: `THEYE ${type} — ${company}`,
          text: message,
        }),
      });
      delivered = res.ok;
    } catch (e) {
      console.error("resend delivery failed", e);
    }
  }

  // The request is acknowledged even without integrations — it is in the
  // logs, and the app falls back to WhatsApp only on network failure.
  return NextResponse.json({ ok: true, delivered });
}
