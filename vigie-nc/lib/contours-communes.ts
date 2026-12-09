// Contours des 33 communes, allégés pour le téléphone (≈ 40 Ko compressés),
// fabriqués par supabase/outils/contours-telephone.py à partir des limites
// officielles (data.gouv.nc, Licence Ouverte 2.0). Chargés une seule fois,
// et seulement s'il y a une annonce de commune ou de province dont le cercle
// contient la position : la position n'est jamais envoyée. Le service
// worker en garde une copie (sans réseau).

import type { ContourCommune } from "./annonces-zone";

export const URL_CONTOURS = "/limites/communes-nc-v1.json";

let enCours: Promise<ContourCommune[] | null> | null = null;

/** Lit le fichier ; liste vide ou invalide : null. */
export function lireContours(donnees: unknown): ContourCommune[] | null {
  const liste = (donnees as { communes?: unknown } | null)?.communes;
  if (!Array.isArray(liste)) return null;
  const ok = liste.filter(
    (c): c is ContourCommune =>
      !!c && typeof c.code === "string" && typeof c.province === "string" && Array.isArray(c.geo),
  );
  return ok.length > 0 ? ok : null;
}

/** Contours (une fois par visite) ; null si injoignables (on réessaiera). */
export function chargerContours(): Promise<ContourCommune[] | null> {
  enCours ??= fetch(URL_CONTOURS)
    .then((r) => (r.ok ? r.json() : null))
    .then(lireContours)
    .catch(() => null)
    .then((c) => {
      if (!c) enCours = null;
      return c;
    });
  return enCours;
}
