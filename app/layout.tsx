import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "AlgoAura Business OS",
  description: "One connected system for running AlgoAura.",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
