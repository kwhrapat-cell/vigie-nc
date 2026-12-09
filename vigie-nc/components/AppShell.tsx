"use client";

import { usePathname } from "next/navigation";

/**
 * Cadre de l'appli. Sur téléphone : une colonne de 448 px au plus.
 * Sur tablette et ordinateur (dès 768 px) : colonne plus large (672 px)
 * pour les écrans de lecture et de saisie, et la carte de l'accueil prend
 * toute la largeur. Espace Pro (/pro) : jusqu'à 72rem sur ordinateur.
 * Espace des organisations (/org) : thème CLAIR (décision de Patrice du
 * 10/12/2026, lib/theme-couleurs.ts) et toute la largeur sur ordinateur
 * (menu à gauche). Les tailles sont dans globals.css (« .app-shell »).
 */
export function AppShell({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  const carte = pathname === "/";
  // Espace Pro : formulaire et carte côte à côte sur ordinateur
  const pro = pathname === "/pro" || pathname?.startsWith("/pro/");
  const org = pathname === "/org" || pathname?.startsWith("/org/");
  return (
    <div
      className={`app-shell${carte ? " app-shell--carte" : ""}${pro ? " app-shell--pro" : ""}${
        org ? " app-shell--org theme-clair" : ""
      } mx-auto min-h-screen flex flex-col bg-void`}
    >
      {children}
    </div>
  );
}
