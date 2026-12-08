// Vigie NC Organisations (étape 2d) : territoire officiel d'une commune ou
// d'une province (limites communales du Gouvernement de la Nouvelle-Calédonie,
// data.gouv.nc, Licence Ouverte 2.0). Logique pure, sans dépendance : testée
// dans tests/territoire.test.ts.

/** Coordonnées GeoJSON d'un MultiPolygon : polygones > anneaux > [lng, lat]. */
export type MultiPolygone = number[][][][];

export type Province = "sud" | "nord" | "iles";

export const PROVINCES: Record<Province, string> = {
  sud: "Province Sud",
  nord: "Province Nord",
  iles: "Province des Îles Loyauté",
};

/** Territoire renvoyé par la base pour une organisation (null : aucun). */
export interface Territoire {
  genre: "commune" | "province";
  code: string;
  nom: string;
  geo: MultiPolygone;
}

/** Commune ou province proposée à la création d'un espace. */
export interface TerritoireChoix {
  code: string;
  nom: string;
  province: Province;
  pris: boolean;
}

/** Source à citer sous la carte (exigée par la Licence Ouverte). */
export const SOURCE_LIMITES = "Limites communales : Gouvernement de la Nouvelle-Calédonie (data.gouv.nc)";

/**
 * Tolérance au bord : les tracés sont simplifiés et une route de bord de mer
 * peut passer juste « dehors ». Un point à moins de MARGE_M mètres du
 * territoire compte comme dedans.
 */
export const MARGE_M = 300;

const M_PAR_DEGRE = 111_320;

/** Code attendu à la création, selon la catégorie (null : aucun territoire). */
export function genreTerritoire(categorie: string): "commune" | "province" | null {
  return categorie === "commune" || categorie === "province" ? categorie : null;
}

/** Vrai si le texte est un code de commune NC (98801 à 98833) ou de province. */
export function codeTerritoireValide(genre: "commune" | "province", code: string): boolean {
  if (genre === "province") return code in PROVINCES;
  if (!/^988\d\d$/.test(code)) return false;
  const n = Number(code.slice(3));
  return n >= 1 && n <= 33;
}

/** Vérifie que la valeur reçue de la base a bien la forme d'un MultiPolygon. */
export function lireGeo(valeur: unknown): MultiPolygone | null {
  const g = typeof valeur === "string" ? safeJson(valeur) : valeur;
  if (!g || typeof g !== "object") return null;
  const { type, coordinates } = g as { type?: unknown; coordinates?: unknown };
  const polys = type === "MultiPolygon" ? coordinates : type === "Polygon" ? [coordinates] : null;
  if (!Array.isArray(polys) || polys.length === 0) return null;
  for (const poly of polys) {
    if (!Array.isArray(poly) || poly.length === 0) return null;
    for (const anneau of poly) {
      if (!Array.isArray(anneau) || anneau.length < 4) return null;
      for (const pt of anneau) {
        if (!Array.isArray(pt) || typeof pt[0] !== "number" || typeof pt[1] !== "number") return null;
      }
    }
  }
  return polys as MultiPolygone;
}

function safeJson(t: string): unknown {
  try {
    return JSON.parse(t);
  } catch {
    return null;
  }
}

/** Rectangle englobant [[latMin, lngMin], [latMax, lngMax]] (pour cadrer la carte). */
export function emprise(geo: MultiPolygone): [[number, number], [number, number]] {
  let latMin = Infinity, lngMin = Infinity, latMax = -Infinity, lngMax = -Infinity;
  for (const poly of geo) {
    for (const [lng, lat] of poly[0]) {
      if (lat < latMin) latMin = lat;
      if (lat > latMax) latMax = lat;
      if (lng < lngMin) lngMin = lng;
      if (lng > lngMax) lngMax = lng;
    }
  }
  return [[latMin, lngMin], [latMax, lngMax]];
}

/** Point dans un anneau (règle pair-impair). */
function dansAnneau(lng: number, lat: number, anneau: number[][]): boolean {
  let dedans = false;
  for (let i = 0, j = anneau.length - 1; i < anneau.length; j = i++) {
    const [xi, yi] = anneau[i];
    const [xj, yj] = anneau[j];
    if (yi > lat !== yj > lat && lng < ((xj - xi) * (lat - yi)) / (yj - yi) + xi) dedans = !dedans;
  }
  return dedans;
}

/** Distance en mètres du point au segment, en projection locale autour du point. */
function distanceSegment(lng: number, lat: number, a: number[], b: number[], kx: number): number {
  const ax = (a[0] - lng) * kx, ay = (a[1] - lat) * M_PAR_DEGRE;
  const bx = (b[0] - lng) * kx, by = (b[1] - lat) * M_PAR_DEGRE;
  const dx = bx - ax, dy = by - ay;
  const l2 = dx * dx + dy * dy;
  const t = l2 === 0 ? 0 : Math.max(0, Math.min(1, -(ax * dx + ay * dy) / l2));
  const px = ax + t * dx, py = ay + t * dy;
  return Math.sqrt(px * px + py * py);
}

/**
 * Vrai si le point est dans le territoire, ou à moins de `margeM` mètres de
 * son bord (tracés simplifiés, routes de bord de mer). Un trou d'un polygone
 * (rare) compte comme dehors, sauf près de son bord.
 */
export function dansTerritoire(lat: number, lng: number, geo: MultiPolygone, margeM = MARGE_M): boolean {
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) return false;
  const kx = M_PAR_DEGRE * Math.cos((lat * Math.PI) / 180);
  const margeLat = margeM / M_PAR_DEGRE;
  const margeLng = margeM / kx;
  for (const poly of geo) {
    // Rectangle du polygone élargi de la marge : écarte vite les îles lointaines.
    let latMin = Infinity, lngMin = Infinity, latMax = -Infinity, lngMax = -Infinity;
    for (const [x, y] of poly[0]) {
      if (y < latMin) latMin = y;
      if (y > latMax) latMax = y;
      if (x < lngMin) lngMin = x;
      if (x > lngMax) lngMax = x;
    }
    if (lat < latMin - margeLat || lat > latMax + margeLat || lng < lngMin - margeLng || lng > lngMax + margeLng) continue;
    if (dansAnneau(lng, lat, poly[0]) && !poly.slice(1).some((trou) => dansAnneau(lng, lat, trou))) return true;
    if (margeM > 0) {
      for (const anneau of poly) {
        for (let i = 1; i < anneau.length; i++) {
          if (distanceSegment(lng, lat, anneau[i - 1], anneau[i], kx) <= margeM) return true;
        }
      }
    }
  }
  return false;
}

/** Libellé court du territoire, pour l'en-tête et les réglages. */
export function libelleTerritoire(t: Pick<Territoire, "genre" | "nom">): string {
  return t.genre === "province" ? t.nom : `Commune de ${t.nom}`;
}

const sansAccent = (t: string) =>
  t.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();

/**
 * Faut-il rappeler le territoire sous le nom ? Non si le nom le dit déjà
 * (« Commune de Païta », « Ville du Mont-Dore » pour Le Mont-Dore…).
 */
export function territoireARappeler(nomOrganisation: string, t: Pick<Territoire, "nom">): boolean {
  const nom = ` ${sansAccent(nomOrganisation)} `;
  const terr = sansAccent(t.nom).replace(/^(l|le|la|les) /, "");
  return !nom.includes(` ${terr} `);
}
