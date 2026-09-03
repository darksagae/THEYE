/**
 * A stand-in for `access_portal`, so a product web can be driven end to end
 * without a Neon database.
 *
 * It exists for two jobs. The first is photographs: `capture.sh` runs each of
 * the eleven webs against it, and a screenshot of an empty table is a
 * screenshot of nothing. The second is the one worth having — it mints tokens
 * in exactly the portal's shape and enforces the same manager gate, so
 * "a dispenser cannot open the books" is something that can be *checked*
 * rather than asserted.
 *
 * The dataset below is the union of every resource every product asks for.
 * One portal serves all eleven because a company database holds exactly one
 * product's tables, so no web ever asks for another's.
 *
 * Two people to sign in as:
 *   grace  / counter   — a dispenser, teacher, or whatever the product calls
 *                        somebody without the keys
 *   miriam / counter   — a manager
 *
 *   FAKE_PORT=4591 FAKE_PRODUCT=pharma_pos FAKE_COMPANY="Acme" node fake_portal.mjs
 */
import { createServer } from "node:http";

const PRODUCT = process.env.FAKE_PRODUCT || "pharma_pos";
const PORT = Number(process.env.FAKE_PORT || 4571);
const MANAGER_ONLY = new Set(["books", "journal", "expenses", "audit", "arrears"]);
const isManager = (r) => ["manager", "owner", "admin"].includes(r);

/**
 * The command catalogue is the *real* one, imported rather than restated.
 *
 * Every stand-in defect this estate has had came from a fake that was wrong in
 * the same direction as the code it was checking: one that accepted only
 * `identifier` when the portal accepts both, one that returned a till's six
 * metrics whatever product asked. A second copy of the write rules would go
 * the same way — it would accept the amount the form happened to send.
 *
 * `commands.ts` imports only types from the rest of the portal, so nothing but
 * this file's own logic comes with it.
 */
const { SPECS, CommandRefused } = await import(
  new URL("../../access_portal/lib/commands.ts", import.meta.url).href
);

/** Bound counter machines, and the queue they have not collected yet. */
const MACHINES = [
  { machineId: "till-main", name: "Front counter", site: "main",
    lastSeenAt: new Date(Date.now() - 4 * 60_000).toISOString() },
  { machineId: "till-annex", name: "Annex counter", site: "annex",
    lastSeenAt: new Date(Date.now() - 26 * 3600_000).toISOString() },
];
const QUEUE = [];
let nextCommandId = 1;

const PEOPLE = {
  grace:  { password: "counter", role: "dispenser", },
  miriam: { password: "counter", role: "manager" },
};

function token(sub, role) {
  const payload = {
    sub, aid: 1, cid: 1, company: process.env.FAKE_COMPANY || "Acme Pharmacy", slug: "acme",
    db: "client_acme", role, product: PRODUCT,
    iat: 1, exp: Math.floor(Date.now() / 1000) + 3600,
  };
  return Buffer.from(JSON.stringify(payload)).toString("base64url") + ".sig";
}
const claimsOf = (req) => {
  const h = req.headers.authorization || "";
  if (!h.startsWith("Bearer ")) return null;
  try { return JSON.parse(Buffer.from(h.slice(7).split(".")[0], "base64url").toString()); }
  catch { return null; }
};

const SALES = [
  { id: 41, branch: "main", receipt_no: "R-0041", at: "2026-09-02T07:42:00Z", operator: "grace", channel: "cash",   total: 12000, discount: 0 },
  { id: 42, branch: "main", receipt_no: "R-0042", at: "2026-09-02T09:15:00Z", operator: "grace", channel: "mobile", total: 38500, discount: 1500 },
  { id: 43, branch: "main", receipt_no: "R-0043", at: "2026-09-02T11:03:00Z", operator: "miriam", channel: "loan",  total: 22000, discount: 0 },
];
const DATA = {
  summary: { salesToday: 72500, salesWeek: 410000, loansOutstanding: 22000, expensesMonth: 96000, lowStock: 7, onShift: 2 },
  sales: SALES,
  "sale-items": [
    { sale_id: 41, branch: "main", name: "Panadol 500mg", qty: 2, unit_price: 6000, total: 12000 },
    { sale_id: 42, branch: "main", name: "Amoxicillin 250mg", qty: 1, unit_price: 40000, total: 38500 },
    { sale_id: 43, branch: "main", name: "Zinc syrup 100ml", qty: 2, unit_price: 11000, total: 22000 },
  ],
  drawer: [{ id: 9, branch: "main", at: "2026-09-01T19:00:00Z", operator: "grace", expected: 410000, counted: 408500, variance: -1500 },
           { id: 8, branch: "main", at: "2026-08-31T19:00:00Z", operator: "miriam", expected: 388000, counted: 388000, variance: 0 }],
  inventory: [
    { id: 1, branch: "main", name: "Panadol 500mg", category: "Analgesic", retail_price: 6000, stock_count: 3, low_stock_threshold: 5, expiry_date: "2026-09-20", batch_no: "B-118", supplier: "Kampala Meds", active: 1 },
    { id: 2, branch: "main", name: "Amoxicillin 250mg", category: "Antibiotic", retail_price: 40000, stock_count: 46, low_stock_threshold: 10, expiry_date: "2027-04-01", batch_no: "B-221", supplier: "Kampala Meds", active: 1 },
    { id: 3, branch: "main", name: "Zinc syrup 100ml", category: "Paediatric", retail_price: 11000, stock_count: 12, low_stock_threshold: 6, expiry_date: "2026-08-01", batch_no: "B-090", supplier: "Nile Pharma", active: 1 },
  ],
  loans: [{ id: 3, branch: "main", customer_name: "Okello J.", contact: "0772 000 111", cash_paid: 5000, balance: 17000, pledged_date: "2026-09-15", status: "open", at: "2026-09-02T11:03:00Z" }],
  expenses: [{ id: 5, branch: "main", description: "Generator fuel", category: "utilities", amount: 60000, operator: "miriam", at: "2026-09-01T08:00:00Z" },
             { id: 6, branch: "main", description: "Cleaning", category: "general", amount: 36000, operator: "grace", at: "2026-08-28T08:00:00Z" }],
  audit: [{ id: 77, branch: "main", at: "2026-09-02T11:04:00Z", operator: "miriam", action: "discount_applied", details: "R-0042 · 1,500" }],
  "purchase-orders": [{ id: 2, branch: "main", po_no: "PO-0002", supplier: "Nile Pharma", at: "2026-08-30T10:00:00Z", operator: "miriam", status: "sent", total_cost: 480000 }],
  branches: [{ id: "main", name: "Main counter" }],
  books: {
    revenue: 4100000, costOfSales: 2600000, expenses: 96000, vatCollected: 738000,
    receivables: 17000, cash: 512000,
    trialBalance: [
      { code: "1000", name: "Cash on hand", kind: "asset", debit: 512000, credit: 0, balance: 512000 },
      { code: "1100", name: "Receivables", kind: "asset", debit: 17000, credit: 0, balance: 17000 },
      { code: "2000", name: "VAT owed", kind: "liability", debit: 0, credit: 738000, balance: 738000 },
      { code: "4000", name: "Sales revenue", kind: "income", debit: 0, credit: 4100000, balance: 4100000 },
      { code: "5000", name: "Cost of sales", kind: "expense", debit: 2600000, credit: 0, balance: 2600000 },
      { code: "6000", name: "Operating expenses", kind: "expense", debit: 96000, credit: 0, balance: 96000 },
    ],
  },
};


Object.assign(DATA, {
  // --- school / secondary / campus ---------------------------------------
  students: [
    { id: 1, branch: "main", admission_no: "A-001", registration_no: "2024/BSC/001", name: "Aisha Nabbosa", class_id: 4, programme_id: 1, gender: "F", date_of_birth: "2015-04-12", guardian_name: "Sarah Nabbosa", guardian_phone: "0772 111 222", active: 1 },
    { id: 2, branch: "main", admission_no: "A-002", registration_no: "2024/BSC/002", name: "Brian Okello", class_id: 4, programme_id: 1, gender: "M", date_of_birth: "2015-09-02", guardian_name: "Joseph Okello", guardian_phone: "0772 333 444", active: 1 },
    { id: 3, branch: "main", admission_no: "A-003", registration_no: "2024/BED/007", name: "Cynthia Ainembabazi", class_id: 5, programme_id: 2, gender: "F", date_of_birth: "2014-01-30", guardian_name: "Grace A.", guardian_phone: "0772 555 666", active: 1 },
  ],
  classes: [ { id: 4, branch: "main", name: "P.4", sort_order: 4 }, { id: 5, branch: "main", name: "P.5", sort_order: 5 } ],
  subjects: [ { id: 1, branch: "main", name: "Mathematics" }, { id: 2, branch: "main", name: "English" } ],
  terms: [ { id: 1, branch: "main", name: "Term 1" }, { id: 2, branch: "main", name: "Term 2" } ],
  teachers: [ { id: 1, branch: "main", name: "Mr Ssemwanga", phone: "0772 777 888", active: 1 }, { id: 2, branch: "main", name: "Ms Achieng", phone: "0772 999 000", active: 1 } ],
  "fee-items": [ { id: 1, branch: "main", class_id: 4, name: "Tuition", amount: 300000, term: "Term 1" } ],
  fees: [
    { id: 11, branch: "main", student_id: 1, term: "Term 1", term_id: 1, semester_id: 1, receipt_no: "RCP-0001", amount: 150000, method: "mobile", operator: "bursar", at: "2026-09-02T08:20:00Z" },
    { id: 12, branch: "main", student_id: 2, term: "Term 1", term_id: 1, semester_id: 1, receipt_no: "RCP-0002", amount: 400000, method: "bank", operator: "bursar", at: "2026-09-02T09:05:00Z" },
  ],
  marks: [
    { id: 1, branch: "main", student_id: 1, subject_id: 1, term: "Term 1", term_id: 1, paper: "P1", score: 78 },
    { id: 2, branch: "main", student_id: 2, subject_id: 1, term: "Term 1", term_id: 1, paper: "P1", score: 55 },
  ],
  attendance: [
    { id: 1, branch: "main", student_id: 1, on_date: "2026-09-01", status: "present", operator: "teacher" },
    { id: 2, branch: "main", student_id: 2, on_date: "2026-09-01", status: "late", operator: "teacher" },
  ],
  timetable: [
    { id: 1, branch: "main", class_id: 4, day: 1, period: 1, subject_id: 1, teacher: "Mr Ssemwanga" },
    { id: 2, branch: "main", class_id: 4, day: 1, period: 2, subject_id: 2, teacher: "Ms Achieng" },
  ],
  arrears: { pupils: [
    { id: 1, admissionNo: "A-001", name: "Aisha Nabbosa", className: "P.4", charged: 400000, paid: 150000, owed: 250000 },
    { id: 3, admissionNo: "A-003", name: "Cynthia Ainembabazi", className: "P.5", charged: 400000, paid: 900000, owed: 0 },
  ], totalOwed: 250000, owing: 1 },
  faculties: [ { id: 1, branch: "main", name: "Science" } ],
  departments: [ { id: 1, branch: "main", name: "Computing", faculty_id: 1 } ],
  programmes: [ { id: 1, branch: "main", name: "BSc Computer Science", department_id: 1 }, { id: 2, branch: "main", name: "BEd Primary", department_id: 1 } ],
  courses: [ { id: 1, branch: "main", name: "Data Structures" }, { id: 2, branch: "main", name: "Databases" } ],
  semesters: [ { id: 1, branch: "main", name: "2026 Semester 1" } ],
  enrolments: [
    { id: 1, branch: "main", student_id: 1, course_id: 1, semester_id: 1, attempt: 1, score: 68, enrolled_at: "2026-02-01" },
    { id: 2, branch: "main", student_id: 2, course_id: 1, semester_id: 1, attempt: 2, score: null, enrolled_at: "2026-02-01" },
  ],

  // --- property ----------------------------------------------------------
  properties: [ { id: 1, branch: "main", name: "Kololo Court", address: "Plot 4", owner_name: "M. Kigozi", management_fee_percent: 8 } ],
  units: [
    { id: 1, branch: "main", property_id: 1, label: "A1", rent: 900000 },
    { id: 2, branch: "main", property_id: 1, label: "A2", rent: 750000 },
    { id: 3, branch: "main", property_id: 1, label: "B1", rent: 1200000 },
  ],
  tenants: [ { id: 1, branch: "main", name: "Okello J.", phone: "0772 000 111" }, { id: 2, branch: "main", name: "Nakato R.", phone: "0772 222 333" } ],
  leases: [
    { id: 1, branch: "main", unit_id: 1, tenant_id: 1, rent: 900000, started_on: "2026-01-01", ended_on: null, active: 1 },
    { id: 2, branch: "main", unit_id: 2, tenant_id: 2, rent: 750000, started_on: "2026-03-01", ended_on: null, active: 1 },
  ],
  charges: [
    { id: 1, branch: "main", lease_id: 1, period: "2026-08", amount: 900000, raised_at: "2026-08-01" },
    { id: 2, branch: "main", lease_id: 1, period: "2026-09", amount: 900000, raised_at: "2026-09-01" },
    { id: 3, branch: "main", lease_id: 2, period: "2026-09", amount: 750000, raised_at: "2026-09-01" },
  ],
  rent: [
    { id: 1, branch: "main", lease_id: 1, receipt_no: "R-001", amount: 900000, operator: "agent", at: "2026-08-03T09:00:00Z" },
    { id: 2, branch: "main", lease_id: 2, receipt_no: "R-002", amount: 900000, operator: "agent", at: "2026-09-04T10:00:00Z" },
  ],
  maintenance: [
    { id: 1, branch: "main", unit_id: 3, summary: "Leaking cistern", cost: 120000, raised_at: "2026-08-20T08:00:00Z", closed_at: "2026-08-22T15:00:00Z" },
    { id: 2, branch: "main", unit_id: 1, summary: "Gate motor", cost: 0, raised_at: "2026-09-01T08:00:00Z", closed_at: null },
  ],

  // --- membership --------------------------------------------------------
  members: [
    { id: 1, branch: "main", member_no: "M-001", name: "Denis Wanyama", joined_at: "2025-06-01", active: 1 },
    { id: 2, branch: "main", member_no: "M-002", name: "Faith Namaganda", joined_at: "2026-01-15", active: 1 },
  ],
  plans: [ { id: 1, branch: "main", name: "Monthly" }, { id: 2, branch: "main", name: "Annual" } ],
  subscriptions: [
    { id: 1, branch: "main", member_id: 1, plan_id: 1, starts_on: "2026-08-10", ends_on: "2026-09-09", price: 100000 },
    { id: 2, branch: "main", member_id: 2, plan_id: 2, starts_on: "2026-01-15", ends_on: "2027-01-14", price: 900000 },
  ],
  payments: [
    { id: 1, branch: "main", member_id: 1, subscription_id: 1, receipt_no: "P-001", amount: 100000, operator: "desk", at: "2026-08-10T07:30:00Z" },
    { id: 2, branch: "main", member_id: 2, subscription_id: 2, receipt_no: "P-002", amount: 900000, operator: "desk", at: "2026-01-15T07:30:00Z" },
  ],
  "check-ins": [
    { id: 1, branch: "main", member_id: 1, at: "2026-09-02T06:10:00Z", allowed: 1 },
    { id: 2, branch: "main", member_id: 2, at: "2026-09-02T17:40:00Z", allowed: 1 },
    { id: 3, branch: "main", member_id: 1, at: "2026-09-01T06:05:00Z", allowed: 0 },
  ],

  // --- restaurant --------------------------------------------------------
  "dining-tables": [ { id: 1, branch: "main", label: "T1", seats: 4 }, { id: 2, branch: "main", label: "T2", seats: 2 } ],
  menu: [
    { id: 1, branch: "main", name: "Grilled tilapia", category: "Mains", price: 38000, available: 1 },
    { id: 2, branch: "main", name: "Katogo", category: "Breakfast", price: 12000, available: 1 },
    { id: 3, branch: "main", name: "Passion juice", category: "Drinks", price: 6000, available: 0 },
  ],
  orders: [
    { id: 1, branch: "main", ticket_no: "T-0001", table_id: 1, kind: "dine_in", status: "paid", opened_at: "2026-09-02T12:10:00Z", closed_at: "2026-09-02T13:05:00Z", operator: "waiter" },
    { id: 2, branch: "main", ticket_no: "T-0002", table_id: null, kind: "takeaway", status: "ready", opened_at: "2026-09-02T13:20:00Z", closed_at: null, operator: "waiter" },
  ],
  "order-items": [
    { id: 1, branch: "main", order_id: 1, name: "Grilled tilapia", quantity: 2, unit_price: 38000 },
    { id: 2, branch: "main", order_id: 2, name: "Katogo", quantity: 1, unit_price: 12000 },
  ],
  "order-payments": [ { id: 1, branch: "main", order_id: 1, amount: 74000, method: "cash", at: "2026-09-02T13:05:00Z" } ],

  // --- social ------------------------------------------------------------
  posts: [
    { id: 1, branch: "main", title: "New stock in", body: "Fresh maize flour landed this morning at the Kololo branch.", status: "published", created_at: "2026-09-01T07:00:00Z", created_by: "grace", source_product: null, source_table: null },
    { id: 2, branch: "main", title: "Low stock alert", body: "Zinc syrup is below reorder level.", status: "draft", created_at: "2026-09-02T06:30:00Z", created_by: "", source_product: PRODUCT, source_table: "products" },
  ],
  schedule: [
    { id: 1, branch: "main", post_id: 1, channel_id: 3, caption: "Fresh maize flour", scheduled_for: "2026-09-01T08:00:00Z", status: "sent", attempts: 1, last_error: "", sent_at: "2026-09-01T08:00:11Z" },
    { id: 2, branch: "main", post_id: 2, channel_id: 4, caption: "Restock soon", scheduled_for: "2026-09-03T08:00:00Z", status: "failed", attempts: 3, last_error: "Meta API: (#200) requires pages_manage_posts permission", sent_at: null },
  ],
  media: [
    { id: 1, branch: "main", filename: "maize.jpg", is_video: 0, bytes: 482113, width: 1600, height: 1200, remote_url: "https://example/1" },
    { id: 2, branch: "main", filename: "shop.mp4", is_video: 1, bytes: 18244096, width: 1080, height: 1920, remote_url: "" },
  ],
  metrics: [
    { id: 1, branch: "main", target_id: 1, metric: "impressions", value: 4120, captured_at: "2026-09-01T18:00:00Z" },
    { id: 2, branch: "main", target_id: 1, metric: "impressions", value: 5310, captured_at: "2026-09-02T18:00:00Z" },
    { id: 3, branch: "main", target_id: 1, metric: "likes", value: 212, captured_at: "2026-09-02T18:00:00Z" },
  ],

  // --- produce -----------------------------------------------------------
  trucks: [
    { id: 1, branch: "main", kind: "offloading", truck_plate: "UBA 123X", seller: "Kasese Coop", buyer: "Yard", commodity: "Maize", buying_price_per_kg: 1450, operator: "yardman", started_at: "2026-09-02T06:00:00Z", registered_at: "2026-09-02T08:10:00Z", status: "registered" },
    { id: 2, branch: "main", kind: "onloading", truck_plate: "UAP 887Z", seller: "Yard", buyer: "Mbale Mills", commodity: "Maize", buying_price_per_kg: 1600, operator: "yardman", started_at: "2026-09-02T10:00:00Z", registered_at: null, status: "open" },
  ],
  offloading: [], onloading: [],
  "bag-weights": [
    { id: 1, branch: "main", truck_id: 1, position: 1, kg: 98.5 },
    { id: 2, branch: "main", truck_id: 1, position: 2, kg: 99.2 },
    { id: 3, branch: "main", truck_id: 2, position: 1, kg: 100.0 },
  ],
  "stock-moves": [
    { id: 1, branch: "main", product_id: 1, flow: "in", volume: 40, unit_cost: 4200, operator: "grace", reason: "delivery", at: "2026-09-01T08:00:00Z" },
    { id: 2, branch: "main", product_id: 3, flow: "out", volume: 2, unit_cost: 0, operator: "grace", reason: "expired", at: "2026-09-02T09:00:00Z" },
  ],
});
DATA.offloading = DATA.trucks.filter((t) => t.kind === "offloading");
DATA.onloading = DATA.trucks.filter((t) => t.kind === "onloading");

createServer(async (req, res) => {
  const url = new URL(req.url, "http://x");
  const send = (code, body) => {
    res.writeHead(code, { "content-type": "application/json" });
    res.end(JSON.stringify(body));
  };

  if (url.pathname === "/api/control/login") {
    let raw = ""; for await (const c of req) raw += c;
    // `username` as well as `identifier`, because the real route accepts
    // both — `String(body.username ?? body.identifier ?? "")`. The control
    // apps send `username` and the webs send `identifier`, and a stand-in
    // that only knows one of them refuses a client that would have worked.
    const body = JSON.parse(raw || "{}");
    const identifier = String(body.username ?? body.identifier ?? "").trim();
    const password = body.password;
    const person = PEOPLE[identifier];
    if (!person || person.password !== password) {
      return send(401, { error: "Incorrect username or password." });
    }
    return send(200, { token: token(identifier, person.role), companyName: process.env.FAKE_COMPANY || "Acme Pharmacy", product: PRODUCT });
  }

  const m = url.pathname.match(/^\/api\/control\/(.+)$/);
  if (!m) return send(404, { error: "no" });
  const claims = claimsOf(req);
  if (!claims) return send(401, { error: "Session expired — sign in again" });
  const resource = m[1];

  if (MANAGER_ONLY.has(resource) && !isManager(claims.role)) {
    return send(403, { error: "That needs a manager's account" });
  }
  if (resource === "summary") {
    // Shaped like the real one: the portal omits a metric whose table the
    // company has not got, and a stand-in that always returns the till's six
    // hides exactly the bug the real change was made to fix — a school
    // reporting "Low stock: 0". Verifying against a fake that is wrong in the
    // same direction as the code is verifying nothing.
    const SHAPE = {
      pharma_pos: ["salesToday","salesWeek","loansOutstanding","expensesMonth","lowStock","onShift"],
      agri_pos: ["salesToday","salesWeek","loansOutstanding","expensesMonth","lowStock","onShift"],
      supermarket_pos: ["salesToday","salesWeek","loansOutstanding","expensesMonth","lowStock","onShift"],
      school_manager: ["salesToday","salesWeek","expensesMonth","pupilsOnRoll"],
      secondary_manager: ["salesToday","salesWeek","expensesMonth","pupilsOnRoll"],
      campus_manager: ["salesToday","salesWeek","expensesMonth","pupilsOnRoll"],
      property_manager: ["salesToday","salesWeek","expensesMonth"],
      membership_manager: ["salesToday","salesWeek","expensesMonth"],
      restaurant_manager: ["salesToday","salesWeek","expensesMonth"],
      produce_system: ["trucksToday","openTrucks","kgOffloadedToday","kgOnloadedToday"],
      // Keeps no journal at all, so the real portal returns an empty object.
      social_manager: [],
    };
    const all = {
      ...DATA.summary,
      pupilsOnRoll: 412,
      trucksToday: 2, openTrucks: 1,
      kgOffloadedToday: 197.7, kgOnloadedToday: 100,
    };
    const keys = SHAPE[PRODUCT] ?? Object.keys(all);
    return send(200, Object.fromEntries(keys.map((k) => [k, all[k]])));
  }
  if (resource === "machines") return send(200, MACHINES);

  if (resource === "outbox") {
    // Shaped exactly like the real `pending()`, `amount` included. Dropping it
    // here would have hidden the figure on the very frame taken to check that
    // the figure now renders — a stand-in wrong in the same direction as the
    // thing it is standing in for.
    return send(200, QUEUE.map((q) => ({
      id: q.id, command: q.command, description: q.description,
      machineId: q.machineId, createdAt: q.createdAt,
      ...(typeof q.payload?.amount === "number" ? { amount: q.payload.amount } : {}),
    })));
  }

  if (resource === "command") {
    if (req.method !== "POST") return send(405, { error: "POST only" });
    let raw = ""; for await (const c of req) raw += c;
    const body = JSON.parse(raw || "{}");
    const spec = SPECS[String(body.command ?? "")];
    if (!spec) return send(404, { error: `There is no '${body.command}' instruction.` });
    if (spec.managerOnly && !isManager(claims.role)) {
      return send(403, { error: "That needs a manager's account." });
    }
    let machineId = String(body.machine ?? "").trim() || null;
    if (!machineId && body.branch) {
      machineId = MACHINES.find((m) => m.site === body.branch)?.machineId ?? null;
    }
    if (!machineId && !spec.broadcast) {
      return send(409, { error: "No counter machine has synced from there yet." });
    }
    // The product must actually keep the table, exactly as the real route
    // checks against the company's mirror.
    if (spec.requires && !(spec.requires in DATA)) {
      return send(409, {
        error: `This product does not keep ${spec.requires}, so there is ` +
               `nothing for that to be written into.`,
      });
    }
    let payload;
    try {
      payload = spec.prepare(body, { sub: claims.sub ?? claims.username, cid: 1, role: claims.role });
    } catch (e) {
      if (e instanceof CommandRefused) return send(e.status, { error: e.message });
      throw e;
    }
    const queued = {
      id: nextCommandId++, command: body.command, machineId,
      description: spec.describe(payload), createdAt: new Date().toISOString(),
      payload,
    };
    QUEUE.push(queued);
    return send(200, { ok: true, ...queued });
  }

  if (resource === "resources") {
    const all = [...Object.keys(DATA), "summary", "books"];
    return send(200, [...new Set(all)].filter((r) => !MANAGER_ONLY.has(r) || isManager(claims.role)).sort());
  }
  if (!(resource in DATA)) return send(404, { error: `unknown resource '${resource}'` });
  return send(200, DATA[resource]);
}).listen(PORT, () => console.log(`fake portal on ${PORT} as ${PRODUCT}`));
