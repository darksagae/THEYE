type Product = {
  id: string;
  icon: string;
  name: string;
  blurb: string;
  features: string[];
  /** Only Movie Box ships an APK; the tills are Windows/Linux only. */
  androidApk?: boolean;
};

const products: Product[] = [
  {
    id: "car_sales_system",
    icon: "🚗",
    name: "Car Sales System",
    blurb:
      "Complete vehicle import & sales management: invoices in 4 selectable formats, quotations, payments, demand letters, reminders, WhatsApp & e-mail automation, tax lookups.",
    features: [
      "Your name, logo & watermark on every invoice",
      "Bank details, socials and signature/QR/stamp from setup",
      "Desktop + phone control center",
      "Own cloud database & AWS per company",
    ],
  },
  {
    id: "agri_pos",
    icon: "🌾",
    name: "Agri POS",
    blurb:
      "Fast point-of-sale for agri-input shops: inventory with pricing rules, replenishment ledger, loans given only at the till, real 80mm receipts.",
    features: [
      "Staff & manager accounts",
      "Cash / mobile / loan with auto change-due",
      "Barcode scanner & label printer optional",
      "Low stock and expiry alerts",
    ],
  },
  {
    id: "pharma_pos",
    icon: "💊",
    name: "Pharma POS",
    blurb:
      "The POS shell tuned for pharmacies: batch numbers, compulsory expiry dates, and expired medicines physically blocked at checkout.",
    features: [
      "90-day expiry radar",
      "Batch tracking per medicine",
      "Same fast checkout & receipts",
    ],
  },
  {
    id: "supermarket_pos",
    icon: "🛒",
    name: "Supermarket POS",
    blurb:
      "Barcode-first retail checkout: scan to sell, print shelf labels, track expenses, audit every action.",
    features: [
      "Barcode scanner & label printer on by default",
      "Manager stats at a glance",
      "Staff shifts & credentials control",
    ],
  },
  {
    id: "movie_box",
    icon: "\ud83c\udfac",
    name: "Movie Box",
    blurb:
      "Your own media library on the TV, the phone and the desktop: a ten-foot interface with poster rails, resume-where-you-left-off, and a remote-friendly layout. Not a till \u2014 it sells nothing.",
    features: [
      "Android TV & Google TV APK, plus Windows and Linux",
      "Navigable entirely with a remote's D-pad",
      "Your catalogue, from a folder scan or your own manifest",
      "Your name and logo \u2014 nothing is bundled",
    ],
    androidApk: true,
  },
  {
    id: "forex_terminal",
    icon: "\ud83d\udcc8",
    name: "Forex Terminal",
    blurb:
      "Live charts and an order ticket against your own broker account, with the limits that stop a bad day becoming a worse one. Demo by default \u2014 a live account sends nothing until you deliberately arm it.",
    features: [
      "Candlestick charts on live prices, cached so they still draw offline",
      "Position size, open-position and daily loss limits, enforced below the screen",
      "Every order written down, refusals and their reasons included",
      "Closed trades post straight into the double-entry books",
    ],
  },
  {
    id: "school_manager",
    icon: "\ud83c\udf93",
    name: "School Management",
    blurb:
      "Fees, students, attendance and the books in one place. Fees are charged per class, so changing one moves every student in it at once.",
    features: [
      "Fee desk with balance, receipt and books in one step",
      "Daily register — mark twice and it corrects, not duplicates",
      "Gradebook and printable report cards, per term",
      "Aggregate over the best four subjects, and a division \u2014 as PLE reports",
      "Grading scale is rows you edit, not something fixed in the software",
      "Timetable that catches a teacher booked in two rooms at once",
    ],
  },
  {
    id: "secondary_manager",
    icon: "\ud83e\uddea",
    name: "Secondary Management",
    blurb:
      "For secondary schools, which run O-level and A-level at the same time under two different assessment regimes. O-level is 20% school-based plus 80% UNEB with achievement levels; A-level is 100% examination with points. Neither carries an aggregate or a division \u2014 UNEB removed both.",
    features: [
      "O-level and A-level side by side, level set per class",
      "Assessment weights are rows you edit \u2014 ready for the 2028 A-level change",
      "Marks per paper, and the paper count is per subject",
      "Result 1 or Result 2 with the reason named, and Project Work as its own component",
      "UACE points over the best three principals plus subsidiaries",
      "Timetable drafted as a table, printed by class and by teacher",
      "Photographs on students and teachers \u2014 optional, initials otherwise",
    ],
  },
  {
    id: "campus_manager",
    icon: "\ud83c\udfdb\ufe0f",
    name: "Campus Management",
    blurb:
      "For universities and tertiary institutions. Students enrol in courses each semester rather than sitting in a class, and the GPA is weighted by credit units \u2014 so a four-credit course counts four times a one-credit one.",
    features: [
      "Faculties, departments, programmes and courses",
      "Coursework and examination as separate weighted components",
      "Credit-weighted GPA and CGPA, and a printable transcript",
      "Normal, probation or discontinued \u2014 with the reason named",
      "Retake rules: warning at the second failure, discontinuation at the third",
      "Intakes and day, evening, weekend or distance study",
      "Certificate to PhD \u2014 and higher degrees carry no class",
      "Fees billed per semester, straight into the books",
    ],
  },
  {
    id: "property_manager",
    icon: "\ud83c\udfe2",
    name: "Property Management",
    blurb:
      "Properties, units, tenants and arrears. Rent follows the lease, so raising an advertised rent never rewrites what a sitting tenant owes.",
    features: [
      "Rent desk with arrears per lease",
      "Month-end is idempotent — run it twice, owe the same",
      "One live lease per unit, enforced",
      "Maintenance tickets, urgent first",
    ],
  },
  {
    id: "membership_manager",
    icon: "\ud83c\udfcb\ufe0f",
    name: "Membership Management",
    blurb:
      "Members, plans and renewals for gyms, clubs and associations. Membership is a dated window, not a flag somebody has to remember to switch off.",
    features: [
      "Front desk check-in that refuses lapsed members",
      "Renew early and keep the days you already paid for",
      "Chase list of who lapses this week",
      "Sell a plan and take the money in one step",
    ],
  },
  {
    id: "restaurant_manager",
    icon: "\ud83c\udf7d\ufe0f",
    name: "Restaurant Management",
    blurb:
      "Order terminal, kitchen display and the books. An order line keeps the price it was sold at, so editing the menu never rewrites yesterday's bills.",
    features: [
      "Kitchen screen readable from across the pass",
      "Tickets go ready on their own when every line is done",
      "A settled bill cannot be settled twice",
      "Cash, mobile money and bank each to their own account",
    ],
  },
  {
    id: "produce_system",
    icon: "🚛",
    name: "Produce System",
    blurb:
      "For produce buyers: record truck offloading & onloading exactly like your paper books — weights in blocks of 5 with balances, then the money summary.",
    features: [
      "Seller amount = total kg × buying price",
      "Worker pay auto-computed per bag weight",
      "Every truck saved & printable",
      "Owner-only or manager + staff mode",
    ],
  },
  {
    id: "social_manager",
    icon: "\ud83d\udce3",
    name: "Social Manager",
    blurb:
      "Plan and write for Facebook, Instagram, YouTube and TikTok in one place. It knows what each platform will refuse and says so while you are writing, not at six in the morning.",
    features: [
      "One post, four platforms, each with its own caption",
      "Live counters against the real limits — 2,200 for Instagram, 63,206 for Facebook",
      "Refuses a PNG for Instagram before it is ever scheduled",
      "Warns which connection dies this weekend",
    ],
  },
];

export default function Home() {
  return (
    <div className="wrap">
      <header className="hero">
        <h1>
          7VoidLabs <span>Software Store</span>
        </h1>
        <p>
          Business systems that brand themselves. Download only the product you
          need — on first launch it asks a short questionnaire and becomes{" "}
          <strong>your company&apos;s</strong> system: your name, your logo,
          your documents, your own private cloud database.
        </p>
      </header>

      <div className="grid">
        {products.map((p) => (
          <div className="card" key={p.id}>
            <div className="icon">{p.icon}</div>
            <h2>{p.name}</h2>
            <span className="badge">Customizes itself on install</span>
            <p>{p.blurb}</p>
            <ul>
              {p.features.map((f) => (
                <li key={f}>{f}</li>
              ))}
            </ul>
            <div className="btnrow">
              <a className="btn" href={`/downloads/${p.id}_windows_x64.zip`}>
                Windows
              </a>
              <a
                className="btn secondary"
                href={`/downloads/${p.id}_linux_x64.zip`}
              >
                Linux
              </a>
              {/* Only Movie Box ships on Android; the tills are desktop-only.
                  arm64 is what Android TV boxes and modern phones run — the
                  other ABIs are on the release page for older hardware. */}
              {p.androidApk && (
                <a
                  className="btn secondary"
                  href={`/downloads/${p.id}_android_arm64.apk`}
                >
                  Android TV
                </a>
              )}
            </div>
          </div>
        ))}
      </div>

      <section className="how">
        <h2>How it works</h2>
        <ol>
          <li>Download the one system your business needs — nothing else.</li>
          <li>
            Run it. The setup questionnaire asks your company name, logo,
            offline/online mode, bank details, document format and more.
          </li>
          <li>
            Choose online mode and we provision a private cloud database just
            for your company — never shared.
          </li>
          <li>
            Want a website or a custom invoice design? One tap inside the app
            notifies us and we take it from there.
          </li>
        </ol>
      </section>

      <footer>
        © {new Date().getFullYear()} 7VoidLabs ·{" "}
        <a href="mailto:support@7void.uk">support@7void.uk</a> · THEYE platform
      </footer>
    </div>
  );
}
