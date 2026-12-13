"use client";

import { useState } from "react";
import { PrimaryButton, SecondaryButton } from "@/components/ui";
import { ANNONCE_DUREES, manqueAnnonce, messageErreurOrg, type BrouillonAnnonce } from "@/lib/org";
import { publierAnnonce } from "@/lib/org-client";
import { ANNONCE_NIVEAU_LABELS, ANNONCE_TEXTE_MAX } from "@/lib/types";
import { CHAMP } from "../OrgEntete";

type Niveau = NonNullable<BrouillonAnnonce["niveau"]>;

const NIVEAUX: { id: Niveau; aide: string; style: string }[] = [
  { id: "info", aide: "Information pratique", style: "border-lagoon bg-lagoon/10" },
  { id: "vigilance", aide: "Soyez prudents", style: "border-warn bg-warn/10" },
  { id: "urgence", aide: "Danger immédiat", style: "border-danger bg-danger/15" },
];

/**
 * Publier une annonce (bandeau en haut de l'appli) pour les habitants du
 * territoire de l'espace (migration 13). Le nom de l'espace est mis par la
 * base ; la notification est facultative, jamais pour une simple info.
 */
export function FormulaireAnnonce({
  orgId,
  nomOrg,
  libelleTerritoire,
  abonnes,
  onPublie,
  onAnnuler,
  texteInitial,
}: {
  orgId: string;
  nomOrg: string;
  libelleTerritoire: string;
  abonnes: number | null;
  onPublie: (notifiee: boolean) => void;
  onAnnuler: () => void;
  /** Proposition du Rapport du territoire, que l'agent relit avant de publier. */
  texteInitial?: string;
}) {
  const [niveau, setNiveau] = useState<Niveau | null>(null);
  const [texte, setTexte] = useState(texteInitial ?? "");
  const [dureeH, setDureeH] = useState(6);
  const [notifier, setNotifier] = useState(false);
  const [occupe, setOccupe] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  const notifiable = niveau !== null && niveau !== "info";
  const manque = manqueAnnonce({ niveau, texte, notifier: notifier && notifiable });

  async function publier() {
    if (manque || !niveau) return;
    setOccupe(true);
    setErreur(null);
    try {
      const r = await publierAnnonce(orgId, { niveau, texte, dureeH, notifier: notifier && notifiable });
      onPublie(r.notifiee);
    } catch (e) {
      setErreur(messageErreurOrg(e, "Publication impossible. Vérifiez la connexion et réessayez."));
    } finally {
      setOccupe(false);
    }
  }

  return (
    <section className="mt-3 rounded-xl border border-line bg-panel px-3 py-4">
      <h2 className="font-display text-[17px] font-semibold">Publier une annonce</h2>
      <p className="mt-1 text-[13px] leading-relaxed text-mist-dim">
        Elle s&apos;affiche en haut de l&apos;appli chez les habitants qui sont dans {libelleTerritoire} (ou
        l&apos;ont choisie comme zone), signée <span className="font-semibold text-lagoon">{nomOrg}</span>.
      </p>

      <p className="mt-4 text-[14px] text-mist-dim">Niveau</p>
      <div className="mt-2 grid grid-cols-3 gap-2" role="radiogroup" aria-label="Niveau de l'annonce">
        {NIVEAUX.map((n) => (
          <button
            key={n.id}
            type="button"
            role="radio"
            aria-checked={niveau === n.id}
            onClick={() => {
              setNiveau(n.id);
              if (n.id === "info") setNotifier(false);
            }}
            className={`flex min-h-[60px] flex-col items-center justify-center rounded-xl border px-1 py-2 text-center ${
              niveau === n.id ? n.style : "border-line bg-panel"
            }`}
          >
            <span className="font-display text-[14.5px] font-semibold">{ANNONCE_NIVEAU_LABELS[n.id]}</span>
            <span className="text-[11.5px] leading-tight text-mist-dim">{n.aide}</span>
          </button>
        ))}
      </div>

      <label htmlFor="annonce-texte" className="mt-4 block text-[14px] text-mist-dim">
        Message
      </label>
      <textarea
        id="annonce-texte"
        value={texte}
        onChange={(e) => setTexte(e.target.value)}
        maxLength={ANNONCE_TEXTE_MAX}
        rows={4}
        placeholder="Ex. : Coupure d'eau à Tontouta demain de 8 h à 12 h."
        className={`${CHAMP} mt-1 resize-y`}
      />
      <p className="mt-0.5 text-right text-[12.5px] text-mist-dim">
        {texte.trim().length}/{ANNONCE_TEXTE_MAX}
      </p>

      <p className="mt-2 text-[14px] text-mist-dim">Reste affichée</p>
      <div className="mt-2 flex flex-wrap gap-1.5" role="radiogroup" aria-label="Durée d'affichage">
        {ANNONCE_DUREES.map((d) => (
          <button
            key={d.heures}
            type="button"
            role="radio"
            aria-checked={dureeH === d.heures}
            onClick={() => setDureeH(d.heures)}
            className={`min-h-[44px] rounded-lg border px-3 text-[13.5px] ${
              dureeH === d.heures ? "border-lagoon bg-lagoon/10 text-mist" : "border-line text-mist-dim"
            }`}
          >
            {d.label}
          </button>
        ))}
      </div>

      {notifiable && (
        <label className="mt-4 flex min-h-[44px] items-start gap-3 text-[14px] leading-snug">
          <input
            type="checkbox"
            checked={notifier}
            onChange={(e) => setNotifier(e.target.checked)}
            className="mt-0.5 h-5 w-5 shrink-0"
          />
          <span>
            Envoyer aussi une notification
            <span className="block text-[13px] text-mist-dim">
              {abonnes === null
                ? "Aux téléphones abonnés aux alertes dans votre territoire."
                : `${abonnes} téléphone${abonnes > 1 ? "s" : ""} abonné${abonnes > 1 ? "s" : ""} aux alertes dans votre territoire.`}{" "}
              3 par jour au plus.
            </span>
          </span>
        </label>
      )}

      {erreur && (
        <p className="mt-3 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}
      {manque && (niveau || texte) && !erreur && <p className="mt-3 text-[13.5px] text-mist-dim">{manque}</p>}

      <PrimaryButton className="mt-4 min-h-[48px]" disabled={!!manque || occupe} onClick={publier}>
        {occupe ? "Publication…" : "Publier l'annonce"}
      </PrimaryButton>
      <SecondaryButton className="mt-2" onClick={onAnnuler} disabled={occupe}>
        Annuler
      </SecondaryButton>
    </section>
  );
}
