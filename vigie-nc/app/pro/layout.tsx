import type { Metadata } from "next";

// Espace Pro (communes et partenaires) : réservé, pas de référencement.
export const metadata: Metadata = {
  title: "Vigie NC Pro",
  robots: { index: false, follow: false },
};

export default function ProLayout({ children }: { children: React.ReactNode }) {
  return children;
}
