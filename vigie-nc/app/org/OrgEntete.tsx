"use client";

import Link from "next/link";
import { Logo } from "@/components/ui";

/** En-tête de l'espace organisation : logo, badge, action à droite (déconnexion…). */
export function OrgEntete({ droite }: { droite?: React.ReactNode }) {
  return (
    <header className="flex items-center gap-3 px-4 pt-4 pb-3">
      <Link href="/org" aria-label="Mes organisations" className="flex items-center gap-3 min-h-[44px]">
        <Logo />
        <span className="rounded-md bg-lagoon px-2 py-0.5 text-[12px] font-bold tracking-[0.08em] text-void">ORG</span>
      </Link>
      <div className="ml-auto">{droite}</div>
    </header>
  );
}

/** Boîte des écrans de l'espace (même allure que /pro). */
export function OrgCarte({ children, className = "" }: { children: React.ReactNode; className?: string }) {
  return (
    <div className={`mx-4 mt-2 max-w-[32rem] rounded-xl border border-line bg-panel px-4 py-5 ${className}`}>
      {children}
    </div>
  );
}

export const CHAMP =
  "mt-2 w-full rounded-xl border border-line bg-panel-2 px-3 py-3 text-[15px] focus:outline-none focus:border-lagoon";
