import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "7VoidLabs Software Store — THEYE",
  description:
    "Download business systems that brand themselves to your company: Car Sales, Agri POS, Pharma POS, Supermarket POS and Produce System.",
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
