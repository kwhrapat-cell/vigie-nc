"use client";

import { useState } from "react";
import { PositionPicker } from "@/components/PositionPicker";
import { PrimaryButton, SecondaryButton, TypeTile } from "@/components/ui";
import type { LatLng } from "@/lib/geo";
import {
  ajouterJours,
  CHANTIER_JOURS_MAX,
  DUREES_PUBLICATION,
  jourNoumea,
  manquePublication,
  messageErreurOrg,
  PUB_DESCRIPTION_MAX,
  PUB_LIEU_MAX,
  typeAlerte,
} from "@/lib/org";
import { publierOfficiel } from "@/lib/org-client";
import { dansTerritoire, type Territoire } from "@/lib/territoire";
import { REPORT_TYPE_SHORT, SIGNALABLE_TYPES } from "@/lib/types";
import { useGeolocation, type GeoPosition } from "@/lib/useGeolocation";
import { CHAMP } from "../OrgEntete";

type TypePublic = (typeof SIGNALABLE_TYPES)[number];

/** Point de départ du formulaire (« Vérifier » un signalement d'habitant, tableau de bord). */
export interface PublicationInitiale {
  type: string;
  lat: number;
  lng: number;
  lieu: string | null;
}

function typePublic(t: string | undefined): TypePublic | null {
  return (SIGNALABLE_TYPES as readonly string[]).includes(t ?? "") ? (t as TypePublic) : null;
}

/**
 * Publier un point « Vérifié » sur la carte PUBLIQUE (étape 3a), au nom de
 * l'espace et dans son territoire. La base vérifie tout (rôle, territoire,
 * limites) ; l'écran guide seulement. `initial` : type, position et lieu
 * d'un signalement d'habitant à vérifier. Même type au même endroit : la
 * base le marque « Vérifié » au lieu de créer un doublon.
 */
export function FormulairePublication({
  orgId,
  nomOrg,
  territoire,
  onPublie,
  onAnnuler,
  initial,
}: {
  initial?: PublicationInitiale | null;
  orgId: string;
  nomOrg: string;
  territoire: Territoire;
  onPublie: (resultat: "cree" | "verifie_existant") => void;
  onAnnuler: () => void;
}) {
  const [type, setType] = useState<TypePublic | null>(() => typePublic(initial?.type));
  const [position, setPosition] = useState<LatLng | null>(() => (initial ? { lat: initial.lat, lng: initial.lng } : null));
  const [gps, setGps] = useState<GeoPosition | null>(null);
  const [lieu, setLieu] = useState(() => (initial?.lieu ?? "").slice(0, PUB_LIEU_MAX));
  const [description, setDescription] = useState("");
  const [dureeH, setDureeH] = useState(24);
  const [chantierLong, setChantierLong] = useState(false);
  const [fin, setFin] = useState("");
  const [prevenir, setPrevenir] = useState(true);
  const [occupe, setOccupe] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const { locate, status } = useGeolocation();

  const aujourdhui = jourNoumea();
  const avecFin = type === "travaux" && chantierLong;
  const dedans = position ? dansTerritoire(position.lat, position.lng, territoire.geo) : false;
  const manque = manquePublication({
    type,
    position,
    dansTerritoire: dedans,
    lieu,
    description,
    fin: avecFin ? fin || null : null,
  });
  const manqueFin = avecFin && !fin ? "Choisissez la date de fin du chantier." : null;
  const alerte = typeAlerte(type);

  async function maPosition() {
    try {
      const p = await locate();
      setGps(p);
      setPosition({ lat: p.lat, lng: p.lng });
    } catch {
      setErreur("Position introuvable : placez le point en touchant la carte.");
    }
  }

  async function publier() {
    if (manque || manqueFin || !type || !position) return;
    setOccupe(true);
    setErreur(null);
    try {
      const r = await publierOfficiel(orgId, {
        type,
        lat: position.lat,
        lng: position.lng,
        lieu,
        description,
        dureeH,
        fin: avecFin ? fin : null,
        prevenir: alerte && prevenir,
      });
      onPublie(r.resultat);
    } catch (e) {
      setErreur(messageErreurOrg(e, "Publication impossible. Vérifiez la connexion et réessayez."));
      setOccupe(false);
    }
  }

  return (
    <div className="rounded-xl border border-ochre/40 bg-panel-2 px-3 py-4">
      <h2 className="font-display text-[17px] font-semibold">
        {initial ? "Vérifier un signalement d'habitant" : "Publier sur la carte publique"}
      </h2>
      {initial && (
        <p className="mt-1 text-[13.5px] leading-relaxed text-mist-dim">
          Type, position et lieu sont repris du signalement : corrigez-les si besoin. En publiant, ce signalement
          passe « Vérifié » à votre nom.
        </p>
      )}
      <p className="mt-1 text-[13px] leading-relaxed text-mist-dim">
        Tout le monde le verra, avec le badge <span className="font-semibold text-lagoon">« Vérifié · {nomOrg} »</span>. Le nom de la
        personne qui publie n&apos;est jamais montré au public.
      </p>

      <p className="mt-4 text-[14px] text-mist-dim">Type</p>
      <div className="mt-2 grid grid-cols-3 gap-2">
        {SIGNALABLE_TYPES.map((t) => (
          <button
            key={t}
            type="button"
            onClick={() => setType(t)}
            aria-pressed={type === t}
            className={`flex min-h-[72px] flex-col items-center justify-center gap-1 rounded-xl border px-1 py-2 text-[12.5px] leading-tight ${
              type === t ? "border-lagoon bg-lagoon/10" : "border-line bg-panel"
            }`}
          >
            <TypeTile type={t} size={32} />
            <span className="text-center">{REPORT_TYPE_SHORT[t]}</span>
          </button>
        ))}
      </div>

      <div className="mt-4 flex items-center justify-between gap-2">
        <p className="text-[14px] text-mist-dim">Position (touchez la carte)</p>
        <button
          type="button"
          onClick={maPosition}
          disabled={status === "locating"}
          className="min-h-[44px] rounded-lg border border-line px-3 text-[13.5px] text-lagoon disabled:opacity-50"
        >
          {status === "locating" ? "Recherche…" : "Ma position"}
        </button>
      </div>
      <div className="relative mt-2 h-[260px] overflow-hidden rounded-xl border border-line">
        <PositionPicker value={position} gps={gps} onChange={setPosition} label="Position du point à publier" />
      </div>
      {position && !dedans && (
        <p className="mt-1 text-[13.5px] text-danger">Ce point est hors de votre territoire : déplacez-le.</p>
      )}

      <label htmlFor="pub-lieu" className="mt-4 block text-[14px] text-mist-dim">
        Lieu
      </label>
      <input
        id="pub-lieu"
        value={lieu}
        maxLength={PUB_LIEU_MAX}
        placeholder="RT1, pont de la Tontouta"
        onChange={(e) => setLieu(e.target.value)}
        className={CHAMP}
      />

      <label htmlFor="pub-description" className="mt-4 block text-[14px] text-mist-dim">
        Précision (facultatif)
      </label>
      <textarea
        id="pub-description"
        value={description}
        maxLength={PUB_DESCRIPTION_MAX}
        rows={2}
        placeholder="Circulation alternée, déviation par…"
        onChange={(e) => setDescription(e.target.value)}
        className={`${CHAMP} resize-y`}
      />

      {type === "travaux" && (
        <label className="mt-4 flex min-h-[44px] items-center gap-3 text-[14px]">
          <input
            type="checkbox"
            checked={chantierLong}
            onChange={(e) => setChantierLong(e.target.checked)}
            className="h-5 w-5 shrink-0"
          />
          Chantier de plusieurs jours (avec une date de fin)
        </label>
      )}
      {avecFin ? (
        <>
          <label htmlFor="pub-fin" className="mt-2 block text-[14px] text-mist-dim">
            Jusqu&apos;au (inclus)
          </label>
          <input
            id="pub-fin"
            type="date"
            value={fin}
            min={aujourdhui}
            max={ajouterJours(aujourdhui, CHANTIER_JOURS_MAX)}
            onChange={(e) => setFin(e.target.value)}
            className={`${CHAMP} min-h-[48px]`}
          />
        </>
      ) : (
        <>
          <p className="mt-4 text-[14px] text-mist-dim">Reste sur la carte</p>
          <div className="mt-2 grid grid-cols-5 gap-1 rounded-xl border border-line bg-panel p-1" role="radiogroup">
            {DUREES_PUBLICATION.map((d) => (
              <button
                key={d.heures}
                type="button"
                role="radio"
                aria-checked={dureeH === d.heures}
                onClick={() => setDureeH(d.heures)}
                className={`min-h-[44px] rounded-lg text-[13px] font-medium ${
                  dureeH === d.heures ? "bg-primary text-white" : "text-mist-dim"
                }`}
              >
                {d.label}
              </button>
            ))}
          </div>
        </>
      )}

      {alerte && (
        <label className="mt-4 flex min-h-[44px] items-start gap-3 text-[14px] leading-snug">
          <input
            type="checkbox"
            checked={prevenir}
            onChange={(e) => setPrevenir(e.target.checked)}
            className="mt-0.5 h-5 w-5 shrink-0"
          />
          <span>
            Prévenir les habitants
            <span className="block text-[13px] text-mist-dim">
              Notification aux personnes dont la zone d&apos;alerte (1 à 10 km) touche ce point.
            </span>
          </span>
        </label>
      )}

      {erreur && (
        <p className="mt-3 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}
      {!erreur && (manque ?? manqueFin) && <p className="mt-3 text-[13.5px] text-mist-dim">{manque ?? manqueFin}</p>}
      <PrimaryButton className="mt-3" disabled={occupe || manque !== null || manqueFin !== null} onClick={publier}>
        {occupe ? "Publication…" : "Publier sur la carte publique"}
      </PrimaryButton>
      <SecondaryButton className="mt-2" disabled={occupe} onClick={onAnnuler}>
        Annuler
      </SecondaryButton>
    </div>
  );
}
