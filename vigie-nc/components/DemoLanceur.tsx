"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { DEMO_DEPART, demoScenario, lancerDemo, quitterDemo, type DemoId } from "@/lib/demo";

/**
 * Boutons de la page /demo : lancer une démonstration (Mont-Dore, espace
 * Pro de Païta, espace Pro du SMTI), y retourner ou la quitter.
 */
export function DemoLanceur({ id, libelle }: { id: DemoId; libelle: string }) {
  // Démo en cours dans l'onglet : lue après le premier rendu (comme le serveur).
  const [enCours, setEnCours] = useState<DemoId | null>(null);
  const [erreur, setErreur] = useState(false);
  useEffect(() => setEnCours(demoScenario()), []);

  if (enCours === id) {
    return (
      <div className="flex flex-col gap-2">
        <Link
          href={DEMO_DEPART[id]}
          className="min-h-[52px] rounded-2xl bg-primary text-white font-display font-semibold text-[16px] flex items-center justify-center"
        >
          Retourner à la démo
        </Link>
        <button
          type="button"
          onClick={quitterDemo}
          className="min-h-[48px] rounded-2xl border border-line bg-panel-2 text-mist font-medium text-[15px]"
        >
          Quitter la démo
        </button>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-2">
      <button
        type="button"
        onClick={() => setErreur(!lancerDemo(id))}
        className="min-h-[52px] rounded-2xl bg-primary text-white font-display font-semibold text-[16px]"
      >
        {libelle}
      </button>
      {enCours && (
        <p className="text-[13px] text-mist-dim">Une autre démonstration est en cours dans cet onglet : elle sera remplacée.</p>
      )}
      {erreur && (
        <p className="text-[14px] text-danger">
          Ce navigateur bloque le stockage de l&apos;onglet (navigation privée ?). Ouvre la démo dans un onglet normal.
        </p>
      )}
    </div>
  );
}
