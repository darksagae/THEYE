import type { Metadata } from "next";
import config from "../site.config.json";
import "./globals.css";

export const metadata: Metadata = {
  title: `${config.companyName} — ${config.tagline}`,
  description: config.about,
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en" style={{ ["--accent" as string]: config.primaryColor }}>
      <body>{children}</body>
    </html>
  );
}
