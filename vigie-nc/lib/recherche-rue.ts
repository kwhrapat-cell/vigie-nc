// Vigie NC Organisations : trouver une rue ou un lieu tapé par un agent
// (décision de Patrice du 13/12/2026 : « l'agent tape le nom de la rue et le
// point se pose sans chercher sur la carte »). Recherche classique sur
// OpenStreetMap (Nominatim), SANS IA, limitée au territoire de l'espace.
// Logique pure, sans dépendance : testée dans tests/recherche-rue.test.ts.

import { dansTerritoire, emprise, type MultiPolygone } from "./territoire";

/** Longueur maximale du texte envoyé au service de cartes. */
export const RUE_TEXTE_MAX = 120;
/** Nombre de propositions montrées à l'agent. */
export const RUE_RESULTATS_MAX = 5;
/** Deux résultats du même nom à moins de cette distance = un seul (rue en plusieurs morceaux). */
export const RUE_DOUBLON_M = 150;

/** Emprise de toute la Calédonie (sans territoire) : lng min, lat max, lng max, lat min. */
const VIEWBOX_NC = "163.5,-19.5,168.2,-22.8";
/** Marge autour du territoire pour la recherche (routes de bord de mer). */
const MARGE_DEG = 0.01;

export interface LieuTrouve {
  lat: number;
  lng: number;
  /** « Rue Jules Ferry » */
  nom: string;
  /** « Centre-ville, Nouméa » (peut être vide) */
  precision: string;
}

/** Nettoie le texte tapé : espaces, longueur. Vide = rien à chercher. */
export function texteRecherche(texte: string): string {
  return texte.replace(/\s+/g, " ").trim().slice(0, RUE_TEXTE_MAX);
}

/**
 * Adresse de la recherche Nominatim. Avec un territoire : rectangle du
 * territoire (un peu élargi) et `bounded=1`, pour ne pas tomber sur la rue
 * du même nom dans une autre commune ; le nom de la commune est ajouté au
 * texte s'il n'y est pas.
 */
export function urlRechercheRue(
  texte: string,
  territoire: { nom: string; genre: "commune" | "province"; geo: MultiPolygone } | null,
): string | null {
  const t = texteRecherche(texte);
  if (t.length < 3) return null;
  let q = t;
  let viewbox = VIEWBOX_NC;
  if (territoire) {
    if (territoire.genre === "commune" && !t.toLowerCase().includes(territoire.nom.toLowerCase())) {
      q = `${t}, ${territoire.nom}`;
    }
    const [[latMin, lngMin], [latMax, lngMax]] = emprise(territoire.geo);
    viewbox = [lngMin - MARGE_DEG, latMax + MARGE_DEG, lngMax + MARGE_DEG, latMin - MARGE_DEG]
      .map((x) => x.toFixed(4))
      .join(",");
  }
  return (
    "https://nominatim.openstreetmap.org/search?format=jsonv2&limit=10&addressdetails=1" +
    `&countrycodes=nc&accept-language=fr&bounded=1&viewbox=${viewbox}&q=${encodeURIComponent(q)}`
  );
}

interface ResultatBrut {
  lat?: unknown;
  lon?: unknown;
  name?: unknown;
  display_name?: unknown;
  address?: Record<string, unknown>;
}

function texte(v: unknown): string {
  return typeof v === "string" ? v.trim() : "";
}

function distanceM(a: { lat: number; lng: number }, b: { lat: number; lng: number }): number {
  const kx = 111_320 * Math.cos((a.lat * Math.PI) / 180);
  const dx = (a.lng - b.lng) * kx;
  const dy = (a.lat - b.lat) * 111_320;
  return Math.sqrt(dx * dx + dy * dy);
}

/**
 * Lit la réponse de Nominatim : garde les résultats en Calédonie et dans le
 * territoire (avec la marge habituelle), retire les doublons (une rue est
 * souvent coupée en plusieurs morceaux dans OpenStreetMap), 5 au plus.
 */
export function lireResultatsRue(reponse: unknown, geo: MultiPolygone | null): LieuTrouve[] {
  if (!Array.isArray(reponse)) return [];
  const liste: LieuTrouve[] = [];
  for (const r of reponse as ResultatBrut[]) {
    if (!r || typeof r !== "object") continue;
    const lat = Number(r.lat);
    const lng = Number(r.lon);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) continue;
    if (lat < -23.5 || lat > -19 || lng < 163 || lng > 169) continue;
    if (geo && !dansTerritoire(lat, lng, geo)) continue;
    const a = r.address ?? {};
    const nom = (texte(r.name) || texte(a.road) || texte(r.display_name).split(",")[0] || "").slice(0, 80);
    if (!nom) continue;
    const quartier = texte(a.suburb) || texte(a.neighbourhood) || texte(a.hamlet) || texte(a.village);
    const commune = texte(a.city) || texte(a.town) || texte(a.municipality) || texte(a.village);
    const precision = [quartier, commune]
      .filter((p, i, arr) => p && p !== nom && arr.indexOf(p) === i)
      .join(", ")
      .slice(0, 80);
    const lieu = { lat, lng, nom, precision };
    const doublon = liste.some(
      (x) => x.nom.toLowerCase() === nom.toLowerCase() && distanceM(x, lieu) < RUE_DOUBLON_M,
    );
    if (doublon) continue;
    liste.push(lieu);
    if (liste.length >= RUE_RESULTATS_MAX) break;
  }
  return liste;
}

/** Texte à mettre dans le champ « Lieu » quand l'agent choisit un résultat. */
export function libelleLieu(l: LieuTrouve): string {
  return (l.precision ? `${l.nom}, ${l.precision}` : l.nom).slice(0, 80);
}
