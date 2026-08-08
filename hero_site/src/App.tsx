import { useState } from 'react';
import { LogIn, UserPlus, Play, Sparkles, Menu, X } from 'lucide-react';
import BoomerangVideoBg from './BoomerangVideoBg';

const VIDEO_SRC =
  'https://d8j0ntlcm91z4.cloudfront.net/user_38xzZboKViGWJOttwIXH07lWA1P/hf_20260511_131941_d136af49-e243-493a-be14-6ff3f24e09e6.mp4';

const NAV_LINKS = [
  { label: 'Work', href: '#work' },
  { label: 'Studio', href: '#studio' },
  { label: 'Process', href: '#process' },
  { label: 'Journal', href: '#journal' },
];

function App() {
  const [menuOpen, setMenuOpen] = useState(false);

  return (
    <section className="relative w-full min-h-screen sm:h-screen overflow-hidden">
      <BoomerangVideoBg src={VIDEO_SRC} className="absolute inset-0 h-full w-full" />

      {/* Navbar */}
      <header className="absolute inset-x-0 top-0 z-30 flex items-center justify-between px-4 sm:px-6 md:px-10 py-4 sm:py-6">
        <a
          href="#top"
          className="flex items-center gap-2 text-[#1f2a1d] transition-opacity hover:opacity-80"
        >
          <Sparkles className="h-5 w-5" />
          <span className="text-lg font-semibold tracking-tight">Verdant</span>
        </a>

        {/* Desktop pill nav */}
        <nav className="hidden md:flex items-center gap-6 bg-white/70 backdrop-blur-md rounded-full pl-6 pr-1 py-1 shadow-sm border border-white/60">
          {NAV_LINKS.map((link) => (
            <a
              key={link.label}
              href={link.href}
              className="text-sm font-medium text-[#2d3a2a] transition-opacity hover:opacity-80"
            >
              {link.label}
            </a>
          ))}

          <a
            href="#login"
            className="flex items-center gap-1.5 text-sm font-medium text-[#2d3a2a] transition-opacity hover:opacity-80"
          >
            <LogIn className="h-4 w-4" />
            Log in
          </a>

          <a
            href="#signup"
            className="flex items-center gap-1.5 rounded-full bg-[#1f2a1d] px-5 py-2.5 text-sm font-medium text-white transition-colors hover:bg-[#2a3827]"
          >
            <UserPlus className="h-4 w-4" />
            Sign up
          </a>
        </nav>

        {/* Mobile hamburger */}
        <button
          type="button"
          aria-label={menuOpen ? 'Close menu' : 'Open menu'}
          aria-expanded={menuOpen}
          onClick={() => setMenuOpen((open) => !open)}
          className="relative z-50 flex h-11 w-11 items-center justify-center rounded-full bg-white/70 backdrop-blur-md shadow-sm border border-white/60 text-[#1f2a1d] md:hidden"
        >
          <Menu
            className={`absolute h-5 w-5 transition-all duration-300 ${
              menuOpen ? 'opacity-0 rotate-90 scale-50' : 'opacity-100 rotate-0 scale-100'
            }`}
          />
          <X
            className={`absolute h-5 w-5 transition-all duration-300 ${
              menuOpen ? 'opacity-100 rotate-0 scale-100' : 'opacity-0 -rotate-90 scale-50'
            }`}
          />
        </button>
      </header>

      {/* Mobile overlay backdrop */}
      <div
        onClick={() => setMenuOpen(false)}
        className={`fixed inset-0 z-40 bg-[#1f2a1d]/30 backdrop-blur-sm transition-opacity duration-300 md:hidden ${
          menuOpen ? 'opacity-100 pointer-events-auto' : 'opacity-0 pointer-events-none'
        }`}
      />

      {/* Mobile drawer */}
      <div
        className={`fixed right-0 top-0 z-40 flex h-full w-[78%] max-w-xs flex-col justify-center gap-8 bg-white/90 backdrop-blur-xl px-8 shadow-xl transition-transform duration-500 ease-[cubic-bezier(0.22,1,0.36,1)] md:hidden ${
          menuOpen ? 'translate-x-0' : 'translate-x-full'
        }`}
      >
        <nav className="flex flex-col gap-6">
          {NAV_LINKS.map((link, i) => (
            <a
              key={link.label}
              href={link.href}
              onClick={() => setMenuOpen(false)}
              style={{ transitionDelay: menuOpen ? `${150 + i * 70}ms` : '0ms' }}
              className={`text-2xl font-medium text-[#1f2a1d] transition-all duration-500 ${
                menuOpen ? 'translate-x-0 opacity-100' : 'translate-x-8 opacity-0'
              }`}
            >
              {link.label}
            </a>
          ))}
        </nav>

        <div
          style={{ transitionDelay: menuOpen ? '400ms' : '0ms' }}
          className={`flex flex-col gap-3 transition-all duration-500 ${
            menuOpen ? 'translate-x-0 opacity-100' : 'translate-x-8 opacity-0'
          }`}
        >
          <a
            href="#login"
            onClick={() => setMenuOpen(false)}
            className="flex items-center justify-center gap-2 rounded-full border border-[#1f2a1d]/20 px-5 py-3 text-sm font-medium text-[#2d3a2a] transition-colors hover:bg-[#1f2a1d]/5"
          >
            <LogIn className="h-4 w-4" />
            Log in
          </a>
          <a
            href="#signup"
            onClick={() => setMenuOpen(false)}
            className="flex items-center justify-center gap-2 rounded-full bg-[#1f2a1d] px-5 py-3 text-sm font-medium text-white transition-colors hover:bg-[#2a3827]"
          >
            <UserPlus className="h-4 w-4" />
            Sign up
          </a>
        </div>
      </div>

      {/* Hero heading */}
      <div className="relative z-10 px-4 sm:px-6 md:px-10 pt-24 sm:pt-28 md:pt-32">
        <h1
          className="max-w-5xl text-[2rem] sm:text-4xl md:text-5xl lg:text-[4.75rem] xl:text-[5.25rem] font-medium leading-[0.95] text-[#336443]"
          style={{ letterSpacing: '-0.035em' }}
        >
          We grow digital worlds
          <br />
          <span className="text-[#85AB8B]">people want to walk into.</span>
        </h1>
      </div>

      {/* Bottom-left block */}
      <div className="absolute left-4 right-4 sm:right-auto sm:left-6 md:left-10 bottom-6 sm:bottom-8 md:bottom-10 z-10 max-w-sm">
        <p className="text-sm sm:text-base leading-snug text-[#3d5638]">
          A studio for brands that would rather be experienced than explained — scroll-driven
          stories, built end to end.
        </p>
        <button
          type="button"
          className="mt-4 rounded-full bg-[#3d5638] px-6 py-3 text-sm font-medium text-white transition-colors hover:bg-[#2d4228]"
        >
          Start a project
        </button>
      </div>

      {/* Bottom-right video */}
      <div className="absolute right-6 md:right-10 bottom-8 md:bottom-10 z-10 hidden sm:flex items-center gap-3 text-white/90 text-sm">
        <button className="flex items-center justify-center w-6 h-6 rounded-full bg-white/20 backdrop-blur-sm hover:bg-white/30 transition-colors">
          <Play className="w-3 h-3 fill-white text-white ml-0.5" />
        </button>
        <span className="font-medium">How we build?</span>
        <span className="text-white/60">1:35</span>
      </div>
    </section>
  );
}

export default App;
