const products = [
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
      "Android TV & Google TV, plus Windows, Linux and phones",
      "Navigable entirely with a remote's D-pad",
      "Your catalogue, from a folder scan or your own manifest",
      "Your name and logo \u2014 nothing is bundled",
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
