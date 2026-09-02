import type { ReactNode } from "react";

import { themeCss, themeBootScript } from "@theye/web-core";
import "@theye/web-core/styles/glass.css";

import { THEME, PRODUCT_NAME } from "../lib/product.ts";

export const metadata = {
  title: PRODUCT_NAME,
  description: "Members, subscriptions and the gate, from anywhere.",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" suppressHydrationWarning>
      <head>
        {/*
          The palette is emitted from the same data the desktop paints from,
          so this product's web and this product's app are the same colour by
          construction rather than by somebody keeping two lists in step.
        */}
        <style dangerouslySetInnerHTML={{ __html: themeCss(THEME) }} />
        {/*
          Runs before React hydrates. Without it somebody who chose dark gets
          a white flash on every navigation.
        */}
        <script dangerouslySetInnerHTML={{ __html: themeBootScript }} />
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link
          rel="preconnect"
          href="https://fonts.gstatic.com"
          crossOrigin=""
        />
        <link
          rel="stylesheet"
          href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400;600&family=IBM+Plex+Mono:wght@400;600&display=swap"
        />
      </head>
      <body>{children}</body>
    </html>
  );
}
