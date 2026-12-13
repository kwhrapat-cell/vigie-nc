"use client";

import { useState } from "react";
import { PositionPicker } from "@/components/PositionPicker";
import { PrimaryButton, SecondaryButton, TypeTile } from "@/components/ui";
import { manqueSignalement, messageErreurOrg, SIG_DESCRIPTION_MAX, SIG_LIEU_MAX } from "@/lib/org";
import { creerSignalementPrive, type SignalementPrive } from "@/lib/org-client";
import { REPORT_TYPE_SHORT, SIGNALABLE_TYPES } from "@/lib/types";
import { useGeolocation, type GeoPosition } from "@/lib/useGeolocation";
import type { LatLng } from "@/lib/geo";
import { libelleLieu, type LieuTrouve } from "@/lib/recherche-rue";
import type { Territoire } from "@/lib/territoire";
import { CHAMP } from "../OrgEntete";
import { ChercherLieu } from "./ChercherLieu";
import { reversePlace } from "@/lib/place";

type TypePrive = (typeof SIGNALABLE_TYPES)[number];

/**
 * Nouveau signalement PRIVÉ : visible des membres de l'organisation
 * seulement, jamais sur la carte publique ni dans les alertes.
 */
export function FormulaireSignalement({
  orgId,
  territoire,
  onCree,
  onAnnuler,
}: {
  orgId: string;
  /** Territoire de l'espace (recherche de rue limitée à lui) ; null ou absent : toute la Calédonie. */
  territoire?: Territoire | null;
  onCree: (s: SignalementPrive) => void;
  onAnnuler: () => void;
}) {
  const [type, setType] = useState<TypePrive | null>(null);
  const [position, setPosition] = useState<LatLng | null>(null);
  const [gps, setGps] = useState<GeoPosition | null>(null);
  const [recentrer, setRecentrer] = useState(0);
  const [lieu, setLieu] = useState("");
  const [description, setDescription] = useState("");
  const [occupe, setOccupe] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const { locate, status } = useGeolocation();

  const manque = manqueSignalement({ type, position, lieu, description });

  function lieuTrouve(l: LieuTrouve) {
    setGps(null);
    setPosition({ lat: l.lat, lng: l.lng });
    setRecentrer((n) => n + 1);
    setLieu((avant) => (avant.trim() ? avant : libelleLieu(l).slice(0, SIG_LIEU_MAX)));
  }

  async function positionPhoto(p: { lat: number; lng: number }) {
    setGps(null);
    setPosition(p);
    setRecentrer((n) => n + 1);
    // Nom de la rue pour le champ « Lieu », s'il est vide (Nominatim, comme Signaler)
    const nom = await reversePlace(p.lat, p.lng);
    if (nom) setLieu((avant) => (avant.trim() ? avant : nom.slice(0, SIG_LIEU_MAX)));
  }

  async function maPosition() {
    try {
      const p = await locate();
      setGps(p);
      setPosition({ lat: p.lat, lng: p.lng });
    } catch {
      setErreur("Position introuvable : placez le point en touchant la carte.");
    }
  }

  async function enregistrer() {
    if (manque || !type || !position) return;
    setOccupe(true);
    setErreur(null);
    try {
      const s = await creerSignalementPrive(orgId, { type, lat: position.lat, lng: position.lng, lieu, description });
      onCree(s);
    } catch (e) {
      setErreur(messageErreurOrg(e, "Enregistrement impossible. Vérifiez la connexion et réessayez."));
      setOccupe(false);
    }
  }

  return (
    <div className="rounded-xl border border-line bg-panel-2 px-3 py-4">
      <h2 className="font-display text-[17px] font-semibold">Nouveau signalement privé</h2>
      <p className="mt-1 text-[13px] leading-relaxed text-mist-dim">
        Visible des membres de votre organisation seulement. Rien n&apos;apparaît sur la carte publique.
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

      <ChercherLieu orgId={orgId} onPhoto={positionPhoto} territoire={territoire ?? null} onChoisir={lieuTrouve} />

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
        <PositionPicker value={position} gps={gps} recentrer={recentrer} onChange={setPosition} label="Position du signalement privé" />
      </div>

      <label htmlFor="sig-lieu" className="mt-4 block text-[14px] text-mist-dim">
        Lieu (facultatif)
      </label>
      <input
        id="sig-lieu"
        value={lieu}
        maxLength={SIG_LIEU_MAX}
        placeholder="RT1, sortie de Païta"
        onChange={(e) => setLieu(e.target.value)}
        className={CHAMP}
      />

      <label htmlFor="sig-description" className="mt-4 block text-[14px] text-mist-dim">
        Description (facultatif)
      </label>
      <textarea
        id="sig-description"
        value={description}
        maxLength={SIG_DESCRIPTION_MAX}
        rows={3}
        onChange={(e) => setDescription(e.target.value)}
        className={`${CHAMP} resize-y`}
      />

      {erreur && (
        <p className="mt-3 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}
      {!erreur && manque && <p className="mt-3 text-[13.5px] text-mist-dim">{manque}</p>}
      <PrimaryButton className="mt-3" disabled={occupe || manque !== null} onClick={enregistrer}>
        {occupe ? "Enregistrement…" : "Enregistrer"}
      </PrimaryButton>
      <SecondaryButton className="mt-2" disabled={occupe} onClick={onAnnuler}>
        Annuler
      </SecondaryButton>
    </div>
  );
}
