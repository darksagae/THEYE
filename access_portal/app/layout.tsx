import type { Metadata } from "next";
import type { ReactNode } from "react";
import "./globals.css";
import { SiteFooter, SiteHeader } from "./shell";

export const metadata: Metadata = {
  title: "THEYE Access Portal",
  description:
    "Cloud control centre for THEYE business systems — sign in to watch your company's sales, stock, debtors and books.",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body>
        <SiteHeader />
        {children}
        <SiteFooter />
      </body>
    </html>
  );
}
