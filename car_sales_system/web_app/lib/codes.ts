/**
 * The integer codes this product stores, turned back into words.
 *
 * `invoices.status`, `payments.method` and `payments.status` are Dart enum
 * *indices* — 0, 1, 2 — not text. Rendering them raw would put "3" in a
 * status column, so the orders below mirror the enums in
 * `desktop_app/lib/models/invoice.dart` and `payment.dart` exactly.
 *
 * That coupling is the risk: reorder an enum on the desktop and every historic
 * row changes meaning, here and in the database. Each list therefore carries
 * the file it came from, and an index past the end reads as its own number
 * rather than silently landing on the wrong word.
 */

/** `enum InvoiceStatus` — models/invoice.dart */
const INVOICE_STATUS = [
  "draft",
  "sent",
  "pending",
  "paid",
  "overdue",
  "cancelled",
];

/** `enum PaymentMethod` — models/payment.dart */
const PAYMENT_METHOD = [
  "cash",
  "cheque",
  "bank transfer",
  "credit card",
  "mobile money",
  "cheque",
  "debit card",
  "paypal",
  "other",
];

/** `enum PaymentStatus` — models/payment.dart */
const PAYMENT_STATUS = [
  "pending",
  "completed",
  "failed",
  "cancelled",
  "refunded",
];

function word(list: string[], value: unknown): string {
  const i = Number(value);
  // Not `list[i] ?? String(value)`: an out-of-range index is a real signal —
  // the desktop grew an enum this web has not been told about — and showing
  // the number is how somebody finds out, rather than seeing a plausible
  // wrong word.
  return Number.isInteger(i) && i >= 0 && i < list.length
    ? list[i]
    : `code ${value ?? "?"}`;
}

export const invoiceStatus = (v: unknown) => word(INVOICE_STATUS, v);
export const paymentMethod = (v: unknown) => word(PAYMENT_METHOD, v);
export const paymentStatus = (v: unknown) => word(PAYMENT_STATUS, v);

/** Which invoice statuses mean money is still owed. */
export function isOutstanding(status: unknown): boolean {
  const s = invoiceStatus(status);
  return s === "sent" || s === "pending" || s === "overdue";
}
