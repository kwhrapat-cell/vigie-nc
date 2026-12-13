"use client";

import { useRef, useState } from "react";
import { EXIF_OCTETS_MAX, lirePositionPhoto, type PositionPhoto } from "@/lib/exif-gps";
import { lireResultatsRue, urlRechercheRue, type LieuTrouve } from "@/lib/recherche-rue";
import { dansTerritoire, type Territoire } from "@/lib/territoire";
import { CHAMP } from "../OrgEntete";

/** Règle de Nominatim : une recherche par seconde au plus. */
const ECART_MIN_MS = 1100;

/**
 * « Rue ou lieu » : l'agent tape le nom d'une rue, touche « Trouver », puis
 * choisit parmi 5 propositions de son territoire ; le point se pose tout seul
 * (décision de Patrice du 13/12/2026, sans IA). Recherche seulement à
 * l'appui du bouton (pas pendant la frappe : interdit par Nominatim). Seul le
 * texte tapé part vers le service de cartes, comme « Trouver sur la carte »
 * de /pro.
 *
 * « Placer avec une photo » : la position GPS écrite dans la photo (EXIF)
 * est lue SUR LE TÉLÉPHONE ; la photo n'est envoyée nulle part.
 */
export function ChercherLieu({
  territoire,
  onChoisir,
  onPhoto,
}: {
  territoire: Territoire | null;
  onChoisir: (lieu: LieuTrouve) => void;
  /** Position lue dans une photo (déjà vérifiée dans le territoire). */
  onPhoto: (p: PositionPhoto) => void;
}) {
  const [texte, setTexte] = useState("");
  const [occupe, setOccupe] = useState(false);
  const [resultats, setResultats] = useState<LieuTrouve[] | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [choisi, setChoisi] = useState<LieuTrouve | null>(null);
  const dernier = useRef(0);
  const fichier = useRef<HTMLInputElement>(null);
  const [photo, setPhoto] = useState<"lecture" | "posee" | "sans" | "dehors" | null>(null);

  const url = urlRechercheRue(texte, territoire);
  const ou = territoire ? (territoire.genre === "commune" ? `à ${territoire.nom}` : `en ${territoire.nom}`) : "en Calédonie";

  async function chercher() {
    if (!url || occupe) return;
    setOccupe(true);
    setErreur(null);
    setResultats(null);
    setChoisi(null);
    const attente = dernier.current + ECART_MIN_MS - Date.now();
    if (attente > 0) await new Promise((r) => setTimeout(r, attente));
    dernier.current = Date.now();
    try {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 8000);
      const res = await fetch(url, { signal: controller.signal, headers: { Accept: "application/json" } });
      clearTimeout(timer);
      if (!res.ok) throw new Error(String(res.status));
      const liste = lireResultatsRue(await res.json(), territoire?.geo ?? null);
      setResultats(liste);
      // Un seul résultat : on le pose tout de suite.
      if (liste.length === 1) choisir(liste[0]);
    } catch {
      setErreur("Recherche impossible pour le moment. Vérifiez la connexion, ou touchez la carte.");
    } finally {
      setOccupe(false);
    }
  }

  function choisir(l: LieuTrouve) {
    setChoisi(l);
    setPhoto(null);
    onChoisir(l);
  }

  async function lirePhoto(f: File | undefined) {
    if (!f) return;
    setPhoto("lecture");
    setChoisi(null);
    setResultats(null);
    setErreur(null);
    let p: PositionPhoto | null = null;
    try {
      p = lirePositionPhoto(await f.slice(0, EXIF_OCTETS_MAX).arrayBuffer());
    } catch {
      p = null;
    }
    if (!p) return setPhoto("sans");
    if (territoire && !dansTerritoire(p.lat, p.lng, territoire.geo)) return setPhoto("dehors");
    setPhoto("posee");
    onPhoto(p);
  }

  return (
    <div className="mt-4">
      <label htmlFor="chercher-lieu" className="block text-[14px] text-mist-dim">
        Rue ou lieu
      </label>
      <form
        className="mt-1 flex gap-2"
        onSubmit={(e) => {
          e.preventDefault();
          void chercher();
        }}
      >
        <input
          id="chercher-lieu"
          type="search"
          value={texte}
          maxLength={120}
          enterKeyHint="search"
          autoComplete="off"
          placeholder="Rue Jules Ferry, école de Boulari…"
          onChange={(e) => setTexte(e.target.value)}
          className={`${CHAMP.replace("mt-2 ", "")} min-w-0 flex-1`}
        />
        <button
          type="submit"
          disabled={!url || occupe}
          className="min-h-[44px] shrink-0 rounded-lg border border-line px-3 text-[14px] font-medium text-lagoon disabled:opacity-50"
        >
          {occupe ? "Recherche…" : "Trouver"}
        </button>
      </form>

      <input
        ref={fichier}
        type="file"
        accept="image/jpeg,image/*"
        className="hidden"
        onChange={(e) => {
          void lirePhoto(e.target.files?.[0]);
          e.target.value = "";
        }}
      />
      <button
        type="button"
        onClick={() => fichier.current?.click()}
        disabled={photo === "lecture"}
        className="mt-2 min-h-[44px] w-full rounded-lg border border-line px-3 text-[14px] text-lagoon disabled:opacity-50"
      >
        {photo === "lecture" ? "Lecture de la photo…" : "Placer avec une photo de l'endroit"}
      </button>
      {photo === "posee" && (
        <p className="mt-2 text-[13px] text-mist-dim" role="status">
          Point posé là où la photo a été prise. Vérifiez sur la carte et déplacez-le du doigt si besoin.
        </p>
      )}
      {photo === "sans" && (
        <p className="mt-2 text-[13.5px] text-mist-dim" role="status">
          Cette photo ne contient pas sa position (certains téléphones la retirent, ou la localisation de
          l&apos;appareil photo est coupée). Tapez la rue, ou touchez la carte.
        </p>
      )}
      {photo === "dehors" && (
        <p className="mt-2 text-[13.5px] text-danger" role="status">
          Cette photo a été prise hors de votre territoire : aucun point posé.
        </p>
      )}

      {erreur && (
        <p className="mt-2 text-[13.5px] text-danger" role="alert">
          {erreur}
        </p>
      )}
      {resultats && resultats.length === 0 && (
        <p className="mt-2 text-[13.5px] text-mist-dim" role="status">
          Rien trouvé {ou}. Essayez un autre nom (sans le numéro), ou touchez la carte.
        </p>
      )}
      {resultats && resultats.length > 1 && (
        <ul className="mt-2 space-y-1" aria-label="Lieux trouvés">
          {resultats.map((l) => {
            const actif = choisi === l;
            return (
              <li key={`${l.lat},${l.lng}`}>
                <button
                  type="button"
                  onClick={() => choisir(l)}
                  aria-pressed={actif}
                  className={`flex min-h-[44px] w-full flex-col justify-center rounded-lg border px-3 py-2 text-left ${
                    actif ? "border-lagoon bg-lagoon/10" : "border-line bg-panel"
                  }`}
                >
                  <span className="text-[14px]">{l.nom}</span>
                  {l.precision && <span className="text-[12.5px] text-mist-dim">{l.precision}</span>}
                </button>
              </li>
            );
          })}
        </ul>
      )}
      {choisi && (
        <p className="mt-2 text-[13px] text-mist-dim" role="status">
          Point posé sur « {choisi.nom} ». Vérifiez sur la carte et déplacez-le du doigt si besoin.
        </p>
      )}
    </div>
  );
}
