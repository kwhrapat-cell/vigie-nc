"use client";

import Link from "next/link";
import { useEffect } from "react";
import { useDemo } from "@/lib/useDemo";

/**
 * Bandeau ROUGE en haut de tous les écrans des APERÇUS Vercel, hors
 * démonstration (décision de Patrice du 10/12/2026, après un signalement
 * de test parti sur la vraie carte depuis un aperçu) : les aperçus
 * partagent la vraie base, tout ce qu'on y publie est réel. Jamais sur
 * vigie-nc.com (app/layout.tsx ne le pose que si VERCEL_ENV = preview).
 * Rouge par exception (normalement réservé au danger et au SOS) : c'est un
 * avertissement de test, jamais vu par le public. Même hauteur que le
 * bandeau de démo (--demo-h de globals.css), retirée de la carte.
 */
export function BandeauApercu() {
  const demo = useDemo();
  useEffect(() => {
    const html = document.documentElement;
    html.classList.toggle("mode-apercu", !demo);
    return () => html.classList.remove("mode-apercu");
  }, [demo]);
  if (demo) return null;
  return (
    <div
      role="alert"
      className="h-[30px] flex items-center justify-center gap-3 px-3 bg-danger-strong text-white text-[13px] font-semibold"
    >
      <span>Aperçu de test · ce que tu publies ici est RÉEL</span>
      <Link
        href="/demo"
        className="relative underline underline-offset-2 before:absolute before:-inset-x-2 before:-inset-y-2 before:content-['']"
      >
        Démos
      </Link>
    </div>
  );
}
