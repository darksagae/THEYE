import Link from "next/link";

/**
 * The frame every page sits in.
 *
 * Each page used to open with its own copy of a `THEYE` pill and end with
 * nothing at all — no way back to the store, and no support address on the one
 * site a customer reaches when something has gone wrong with software they
 * paid for. Both live here now, so a page renders its own content and nothing
 * else.
 */
export function SiteHeader() {
  return (
    <header className="site-header">
      <div className="site-header__inner">
        <Link href="/" className="mark">
          <span className="mark__glyph" aria-hidden="true">
            T
          </span>
          <span className="mark__name">
            THEYE <span className="mark__sub">Access Portal</span>
          </span>
        </Link>
      </div>
    </header>
  );
}

export function SiteFooter() {
  return (
    <footer className="site-footer">
      <div className="site-footer__inner">
        <span>
          THEYE is built by 7VoidLabs. Your company&apos;s data stays in its own
          database.
        </span>
        <nav>
          <a href="https://theye.7void.uk">Products</a>
          <a href="mailto:support@7void.uk">support@7void.uk</a>
        </nav>
      </div>
    </footer>
  );
}
