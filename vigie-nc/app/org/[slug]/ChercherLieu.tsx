"use client";

import { useRef, useState } from "react";
import { lireResultatsRue, urlRechercheRue, type LieuTrouve } from "@/lib/recherche-rue";
import type { Territoire } from "@/lib/territoire";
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
 */
export function ChercherLieu({
  territoire,
  onChoisir,
}: {
  territoire: Territoire | null;
  onChoisir: (lieu: LieuTrouve) => void;
}) {
  const [texte, setTexte] = useState("");
  const [occupe, setOccupe] = useState(false);
  const [resultats, setResultats] = useState<LieuTrouve[] | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [choisi, setChoisi] = useState<LieuTrouve | null>(null);
  const dernier = useRef(0);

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
    onChoisir(l);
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
