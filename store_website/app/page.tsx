import {
  ArrowUpRight,
  Car,
  Check,
  Download,
  Mail,
  Pill,
  ShoppingCart,
  Sparkles,
  Truck,
  Wheat,
  type LucideIcon,
} from "lucide-react";
import Hero from "./components/Hero";

const PORTAL_URL = "https://accesstheye.7void.uk";

type Product = {
  id: string;
  Icon: LucideIcon;
  name: string;
  blurb: string;
  features: string[];
};

const products: Product[] = [
  {
    id: "car_sales_system",
    Icon: Car,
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
    Icon: Wheat,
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
    Icon: Pill,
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
    Icon: ShoppingCart,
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
    id: "produce_system",
    Icon: Truck,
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

const steps = [
  {
    title: "Download one system",
    body: "Only the product your business actually needs — Windows or Linux, no bundle, no extras.",
  },
  {
    title: "Answer the questionnaire",
    body: "Company name, logo, offline or online mode, bank details, document format. It runs once, on first launch.",
  },
  {
    title: "Get your own database",
    body: "Choose online mode and we provision a private cloud database for your company alone — never shared with another client.",
  },
  {
    title: "Ask for extras in-app",
    body: "Want a website or a custom invoice design? One tap inside the app notifies us and we take it from there.",
  },
];

export default function Home() {
  return (
    <main>
      <Hero />

      {/* Products */}
      <section
        id="products"
        className="bg-[#f4f6f1] px-4 sm:px-6 md:px-10 py-16 sm:py-20 md:py-28"
      >
        <div className="max-w-6xl mx-auto">
          <div className="flex items-center gap-2 text-[#3d5638] mb-4">
            <Sparkles className="w-4 h-4" />
            <span className="text-xs font-semibold uppercase tracking-[0.14em]">
              The Systems
            </span>
          </div>
          <h2
            className="font-normal leading-[0.95] text-[#336443] text-[1.75rem] sm:text-4xl md:text-5xl max-w-3xl"
            style={{ letterSpacing: "-0.035em" }}
          >
            Five systems.{" "}
            <span className="text-[#85AB8B]">Pick the one that is yours.</span>
          </h2>
          <p className="mt-5 text-[#4b5b47] text-sm sm:text-base leading-relaxed max-w-xl">
            Every product below ships the same way: it installs, asks who you
            are, and then prints, bills and reports under your own brand.
          </p>

          <div className="mt-10 sm:mt-14 grid gap-5 sm:gap-6 grid-cols-1 md:grid-cols-2 lg:grid-cols-3">
            {products.map(({ id, Icon, name, blurb, features }) => (
              <article
                key={id}
                className="group flex flex-col bg-white border border-[#1f2a1d]/10 rounded-3xl p-6 sm:p-7 shadow-sm hover:shadow-md hover:border-[#85AB8B]/60 transition-all duration-300"
              >
                <div className="flex items-center justify-center w-11 h-11 rounded-2xl bg-[#85AB8B]/15 text-[#336443] transition-colors duration-300 group-hover:bg-[#85AB8B]/25">
                  <Icon className="w-5 h-5" />
                </div>

                <h3 className="mt-5 text-lg sm:text-xl font-semibold text-[#1f2a1d] tracking-tight">
                  {name}
                </h3>
                <span className="mt-2 w-fit text-[11px] font-semibold text-[#3d5638] bg-[#85AB8B]/15 rounded-full px-3 py-1">
                  Customizes itself on install
                </span>

                <p className="mt-4 text-sm text-[#4b5b47] leading-relaxed">
                  {blurb}
                </p>

                <ul className="mt-5 flex-1 flex flex-col gap-2">
                  {features.map((f) => (
                    <li
                      key={f}
                      className="flex items-start gap-2 text-[13px] text-[#4b5b47] leading-snug"
                    >
                      <Check className="w-3.5 h-3.5 mt-0.5 shrink-0 text-[#85AB8B]" />
                      {f}
                    </li>
                  ))}
                </ul>

                <div className="mt-7 flex items-center gap-3 flex-wrap">
                  <a
                    href={`/downloads/${id}_windows_x64.zip`}
                    className="flex items-center gap-2 bg-[#1f2a1d] hover:bg-[#2a3827] text-white text-sm font-medium px-5 py-2.5 rounded-full transition-colors"
                  >
                    <Download className="w-3.5 h-3.5" />
                    Windows
                  </a>
                  <a
                    href={`/downloads/${id}_linux_x64.zip`}
                    className="flex items-center gap-2 border border-[#1f2a1d]/20 hover:border-[#1f2a1d]/50 text-[#1f2a1d] text-sm font-medium px-5 py-2.5 rounded-full transition-colors"
                  >
                    <Download className="w-3.5 h-3.5" />
                    Linux
                  </a>
                </div>
              </article>
            ))}
          </div>
        </div>
      </section>

      {/* How it works */}
      <section
        id="how"
        className="bg-[#1f2a1d] px-4 sm:px-6 md:px-10 py-16 sm:py-20 md:py-28"
      >
        <div className="max-w-6xl mx-auto">
          <div className="flex items-center gap-2 text-[#85AB8B] mb-4">
            <Sparkles className="w-4 h-4" />
            <span className="text-xs font-semibold uppercase tracking-[0.14em]">
              The Process
            </span>
          </div>
          <h2
            className="font-normal leading-[0.95] text-white text-[1.75rem] sm:text-4xl md:text-5xl max-w-3xl"
            style={{ letterSpacing: "-0.035em" }}
          >
            From download to{" "}
            <span className="text-[#85AB8B]">your own system</span>
          </h2>

          <ol className="mt-10 sm:mt-14 grid gap-px bg-white/10 rounded-3xl overflow-hidden grid-cols-1 sm:grid-cols-2 lg:grid-cols-4">
            {steps.map((step, i) => (
              <li
                key={step.title}
                className="bg-[#1f2a1d] p-6 sm:p-7 hover:bg-[#2a3827] transition-colors duration-300"
              >
                <span className="text-sm font-semibold text-[#85AB8B]">
                  {String(i + 1).padStart(2, "0")}
                </span>
                <h3 className="mt-3 text-base sm:text-lg font-semibold text-white tracking-tight">
                  {step.title}
                </h3>
                <p className="mt-2 text-[13px] sm:text-sm text-white/70 leading-relaxed">
                  {step.body}
                </p>
              </li>
            ))}
          </ol>
        </div>
      </section>

      {/* Support */}
      <section
        id="support"
        className="bg-[#e9ede3] px-4 sm:px-6 md:px-10 py-16 sm:py-20"
      >
        <div className="max-w-6xl mx-auto flex flex-col lg:flex-row lg:items-end lg:justify-between gap-10">
          <div className="max-w-xl">
            <h2
              className="font-normal leading-[0.95] text-[#336443] text-[1.75rem] sm:text-4xl"
              style={{ letterSpacing: "-0.035em" }}
            >
              Need it set up{" "}
              <span className="text-[#85AB8B]">for your shop?</span>
            </h2>
            <p className="mt-5 text-[#4b5b47] text-sm sm:text-base leading-relaxed">
              Tell us the business and we will pick the system, walk the setup
              wizard with you, and provision your private cloud database. Already
              a client? Your licence keys, reports and staff accounts live in the
              portal.
            </p>
          </div>

          <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-3 shrink-0">
            <a
              href="mailto:support@7void.uk"
              className="flex items-center justify-center gap-2 bg-[#3d5638] hover:bg-[#2d4228] text-white text-sm font-semibold px-6 py-3 rounded-full transition-colors shadow-sm"
            >
              <Mail className="w-4 h-4" />
              support@7void.uk
            </a>
            <a
              href={PORTAL_URL}
              className="flex items-center justify-center gap-2 border border-[#1f2a1d]/20 hover:border-[#1f2a1d]/50 text-[#1f2a1d] text-sm font-semibold px-6 py-3 rounded-full transition-colors"
            >
              Client Portal
              <ArrowUpRight className="w-4 h-4" />
            </a>
          </div>
        </div>
      </section>

      <footer className="bg-[#1f2a1d] px-4 sm:px-6 md:px-10 py-8">
        <div className="max-w-6xl mx-auto flex flex-col sm:flex-row items-center justify-between gap-3 text-xs text-white/60">
          <span>© {new Date().getFullYear()} 7VoidLabs · THEYE platform</span>
          <a
            href="mailto:support@7void.uk"
            className="text-white/80 hover:text-white transition-colors"
          >
            support@7void.uk
          </a>
        </div>
      </footer>
    </main>
  );
}
