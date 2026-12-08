import type { Metadata } from "next";

// Vigie NC Organisations (espace client des communes, entreprises…) :
// réservé, pas de référencement.
export const metadata: Metadata = {
  title: "Vigie NC Organisations",
  robots: { index: false, follow: false },
};

export default function OrgLayout({ children }: { children: React.ReactNode }) {
  return children;
}
