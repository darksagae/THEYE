"use client";

/**
 * Light, dark, or whatever the machine says — the same three choices the
 * desktop's `ThemeProvider` offers, so a person who set their till to light
 * does not meet a dark website.
 *
 * The stored value uses the desktop's own vocabulary ("light" / "dark" /
 * "system") rather than a boolean, because "system" is a real answer and a
 * boolean cannot hold it.
 */

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useState,
  type ReactNode,
} from "react";

export type ThemeMode = "light" | "dark" | "system";

const STORAGE_KEY = "theye_theme_mode";

interface ThemeContextValue {
  mode: ThemeMode;
  setMode: (mode: ThemeMode) => void;
}

const ThemeContext = createContext<ThemeContextValue>({
  mode: "system",
  setMode: () => {},
});

export function useThemeMode(): ThemeContextValue {
  return useContext(ThemeContext);
}

function apply(mode: ThemeMode): void {
  const root = document.documentElement;
  // System stamps nothing, which is what leaves `prefers-color-scheme` in
  // charge. Stamping "system" would match neither of the CSS guards.
  if (mode === "system") root.removeAttribute("data-theme");
  else root.setAttribute("data-theme", mode);
}

export function ThemeProvider({ children }: { children: ReactNode }) {
  const [mode, setModeState] = useState<ThemeMode>("system");

  // Read on mount rather than during render: the server has no localStorage,
  // and a value read during render would make the first paint disagree with
  // the markup React hydrated.
  useEffect(() => {
    let stored: string | null = null;
    try {
      stored = window.localStorage.getItem(STORAGE_KEY);
    } catch {
      // A browser set to block site data. The default is still a working page.
    }
    if (stored === "light" || stored === "dark" || stored === "system") {
      setModeState(stored);
      apply(stored);
    }
  }, []);

  const setMode = useCallback((next: ThemeMode) => {
    setModeState(next);
    apply(next);
    try {
      window.localStorage.setItem(STORAGE_KEY, next);
    } catch {
      // The choice still holds for this visit.
    }
  }, []);

  return (
    <ThemeContext.Provider value={{ mode, setMode }}>
      {children}
    </ThemeContext.Provider>
  );
}

/**
 * Runs before React hydrates, so a person who chose dark does not get a white
 * flash on every navigation. Inline this in the document `<head>`.
 */
export const themeBootScript = `
try {
  var m = localStorage.getItem(${JSON.stringify(STORAGE_KEY)});
  if (m === "light" || m === "dark") {
    document.documentElement.setAttribute("data-theme", m);
  }
} catch (e) {}
`.trim();
