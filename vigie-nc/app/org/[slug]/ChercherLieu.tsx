"use client";

import { useRef, useState } from "react";
import { EXIF_OCTETS_MAX, lirePositionPhoto, type PositionPhoto } from "@/lib/exif-gps";
import { lireResultatsRue, urlRechercheRue, type LieuTrouve } from "@/lib/recherche-rue";
import { dansTerritoire, type Territoire } from "@/lib/territoire";
import { phraseIndices, requetesIndices } from "@/lib/lieu-photo";
import { messageErreurOrg } from "@/lib/org";
import { lireLieuPhoto } from "@/lib/org-client";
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
 *
 * Photo SANS position : l'agent peut demander à l'IA de lire les panneaux
 * et enseignes (décision de Patrice du 13/12/2026, espaces payants ou en
 * essai). Une copie réduite sans métadonnées part vers /api/org/lieu-photo ;
 * l'IA renvoie des noms, cherchés ici sur OpenStreetMap ; l'agent choisit
 * (jamais posé tout seul : l'IA peut se tromper).
 */
export function ChercherLieu({
  orgId,
  territoire,
  onChoisir,
  onPhoto,
}: {
  orgId: string;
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
  /** Photo sans position, gardée pour la proposer à l'IA. */
  const photoSans = useRef<File | null>(null);
  const [ia, setIa] = useState<"lecture" | "fini" | null>(null);
  const [phraseIa, setPhraseIa] = useState<string | null>(null);

  const url = urlRechercheRue(texte, territoire);
  const ou = territoire ? (territoire.genre === "commune" ? `à ${territoire.nom}` : `en ${territoire.nom}`) : "en Calédonie";

  /** Une recherche Nominatim, en respectant une seconde d'écart. */
  async function rechercher(adresse: string): Promise<LieuTrouve[]> {
    const attente = dernier.current + ECART_MIN_MS - Date.now();
    if (attente > 0) await new Promise((r) => setTimeout(r, attente));
    dernier.current = Date.now();
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    try {
      const res = await fetch(adresse, { signal: controller.signal, headers: { Accept: "application/json" } });
      if (!res.ok) throw new Error(String(res.status));
      return lireResultatsRue(await res.json(), territoire?.geo ?? null);
    } finally {
      clearTimeout(timer);
    }
  }

  async function chercher() {
    if (!url || occupe) return;
    setOccupe(true);
    setErreur(null);
    setResultats(null);
    setChoisi(null);
    setPhraseIa(null);
    try {
      const liste = await rechercher(url);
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

  async function demanderIa() {
    const f = photoSans.current;
    if (!f || ia === "lecture") return;
    setIa("lecture");
    setErreur(null);
    setResultats(null);
    setPhraseIa(null);
    try {
      const { base64PourAnalyse } = await import("@/lib/photo-outils");
      const indices = await lireLieuPhoto(orgId, await base64PourAnalyse(f));
      setPhraseIa(phraseIndices(indices));
      const trouves: LieuTrouve[] = [];
      for (const q of requetesIndices(indices)) {
        const adresse = urlRechercheRue(q, territoire);
        if (!adresse) continue;
        try {
          for (const l of await rechercher(adresse)) {
            if (!trouves.some((t) => Math.abs(t.lat - l.lat) < 0.001 && Math.abs(t.lng - l.lng) < 0.001)) trouves.push(l);
          }
        } catch {
          // Une recherche ratée n'empêche pas les autres.
        }
      }
      // Jamais posé tout seul : l'agent choisit, même s'il n'y a qu'un lieu.
      setResultats(trouves.slice(0, 5));
      setPhoto(null);
      photoSans.current = null;
    } catch (e) {
      setErreur(messageErreurOrg(e, "L'IA n'a pas pu lire la photo. Réessayez, ou tapez la rue."));
    } finally {
      setIa("fini");
    }
  }

  async function lirePhoto(f: File | undefined) {
    if (!f) return;
    setPhoto("lecture");
    setChoisi(null);
    setResultats(null);
    setErreur(null);
    setPhraseIa(null);
    setIa(null);
    photoSans.current = null;
    let p: PositionPhoto | null = null;
    try {
      p = lirePositionPhoto(await f.slice(0, EXIF_OCTETS_MAX).arrayBuffer());
    } catch {
      p = null;
    }
    if (!p) {
      photoSans.current = f;
      return setPhoto("sans");
    }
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
        <div className="mt-2" role="status">
          <p className="text-[13.5px] text-mist-dim">
            Cette photo ne contient pas sa position (certains téléphones la retirent, ou la localisation de
            l&apos;appareil photo est coupée). L&apos;IA peut lire les panneaux de rue et les enseignes visibles
            pour proposer des lieux.
          </p>
          <button
            type="button"
            onClick={() => void demanderIa()}
            disabled={ia === "lecture"}
            className="mt-2 min-h-[44px] w-full rounded-lg bg-primary px-3 text-[14px] font-semibold text-white disabled:opacity-60"
          >
            {ia === "lecture" ? "L'IA lit la photo…" : "Demander à l'IA de lire la photo"}
          </button>
          <p className="mt-1 text-[12.5px] text-mist-dim">
            Une copie réduite, sans position ni date, est envoyée à l&apos;IA puis effacée. Sinon, tapez la rue ou
            touchez la carte.
          </p>
        </div>
      )}
      {phraseIa && (
        <p className="mt-2 text-[13.5px]" role="status">
          {phraseIa}
          {resultats && resultats.length > 0 && " Choisissez le bon lieu ci-dessous, puis vérifiez sur la carte."}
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
      {resultats && (resultats.length > 1 || (phraseIa !== null && resultats.length === 1 && !choisi)) && (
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
