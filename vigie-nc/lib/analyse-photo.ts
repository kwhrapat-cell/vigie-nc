// Analyse d'une photo par l'IA (« photo d'abord », décision de Patrice du
// 07/12/2026) : à partir de la photo, l'IA propose le type d'événement et une
// courte description, et dit où se trouvent les personnes et les plaques
// d'immatriculation pour que le téléphone les floute. La personne garde le
// dernier mot : elle confirme le type, ou en choisit un autre ; elle choisit
// elle-même le niveau de risque (jamais proposé par l'IA).
//
// Ce fichier est partagé par le serveur (lib/ia.ts, /api/analyser-photo) et
// le téléphone (/signaler) : rien qui dépende de l'un ou de l'autre.

import { SIGNALABLE_TYPES, type ReportType } from "./types";

export type TypeSignalable = Exclude<ReportType, "sos">;

/** Zone à flouter, en fractions de l'image (0 = bord gauche / haut, 1 = bord droit / bas). */
export interface ZonePhoto {
  x: number;
  y: number;
  largeur: number;
  hauteur: number;
}

export interface AnalysePhoto {
  /** type proposé, ou null si l'IA n'est pas assez sûre (choix à la main) */
  type: TypeSignalable | null;
  /** courte description proposée (modifiable), ou null */
  description: string | null;
  /** personnes et plaques à flouter */
  zones: ZonePhoto[];
}

/** « On dirait … » : le type proposé, en phrase. */
export const PHRASE_PROPOSITION: Record<TypeSignalable, string> = {
  accident: "un accident",
  inondation: "une inondation",
  feu: "un feu ou de la fumée",
  route_coupee: "une route coupée",
  danger: "un danger sur la route",
  travaux: "des travaux",
  meteo: "une météo dangereuse",
  trafic_dense: "du trafic dense",
  chaussee_degradee: "une chaussée dégradée",
  autre: "un autre événement",
};

export const ANALYSE_DESCRIPTION_MAX = 160;
export const ANALYSE_ZONES_MAX = 12;
// Marge ajoutée autour d'une zone (l'IA situe les choses à peu près) :
// mieux vaut flouter un peu trop large que laisser dépasser un bras.
export const MARGE_ZONE = 0.25;

const NUMERO = /(?:\d[\s.-]?){6,}/;
const LIEN = /https?:\/\/|www\.|@[a-z0-9-]+\./i;
// Mêmes règles que lib/ia.ts (jamais « route libre » ni « confirmé ») :
// version courte, la description est relue par la personne avant publication.
const INTERDIT =
  /\bconfirmé(?:e|es|s)?(?![\p{L}])|\b(?:libres?|d[ée]gag[ée]e?s?|sans\s+danger|praticables?)(?![\p{L}])|\btout\s+est\s+calme\b|\ben\s+toute\s+s[ée]curit[ée]/iu;

function nombre(v: unknown): number | null {
  return typeof v === "number" && Number.isFinite(v) ? v : null;
}

const borne = (v: number) => Math.min(1, Math.max(0, v));

/** Garde une zone utilisable : dans l'image, ni vide ni minuscule. */
export function nettoyerZone(brut: unknown): ZonePhoto | null {
  const o = (brut ?? {}) as Record<string, unknown>;
  const x = nombre(o.x);
  const y = nombre(o.y);
  const l = nombre(o.largeur);
  const h = nombre(o.hauteur);
  if (x === null || y === null || l === null || h === null) return null;
  if (l <= 0 || h <= 0) return null;
  const x1 = borne(x);
  const y1 = borne(y);
  const x2 = borne(x + l);
  const y2 = borne(y + h);
  if (x2 - x1 < 0.005 || y2 - y1 < 0.005) return null;
  return { x: x1, y: y1, largeur: x2 - x1, hauteur: y2 - y1 };
}

/** Zone agrandie de MARGE_ZONE de chaque côté, sans sortir de l'image. */
export function agrandirZone(z: ZonePhoto, marge = MARGE_ZONE): ZonePhoto {
  const mx = z.largeur * marge;
  const my = z.hauteur * marge;
  const x1 = borne(z.x - mx);
  const y1 = borne(z.y - my);
  const x2 = borne(z.x + z.largeur + mx);
  const y2 = borne(z.y + z.hauteur + my);
  return { x: x1, y: y1, largeur: x2 - x1, hauteur: y2 - y1 };
}

/** Description proposée prête à afficher, ou null. */
export function nettoyerDescription(brut: unknown): string | null {
  if (typeof brut !== "string") return null;
  let t = brut.replace(/[\s\u0000-\u001f\u007f]+/g, " ").replace(/^["«“\s]+|["»”\s]+$/g, "").trim();
  if (t.length < 5) return null;
  if (NUMERO.test(t) || LIEN.test(t) || INTERDIT.test(t)) return null;
  if (t.length > ANALYSE_DESCRIPTION_MAX) {
    const coupe = t.slice(0, ANALYSE_DESCRIPTION_MAX - 1);
    const espace = coupe.lastIndexOf(" ");
    t = `${(espace > ANALYSE_DESCRIPTION_MAX * 0.6 ? coupe.slice(0, espace) : coupe).replace(/[\s,;:.]+$/, "")}…`;
  }
  return t;
}

/**
 * Réponse de l'IA → proposition. Type gardé seulement si la photo montre bien
 * un événement de la route ET que l'IA est assez sûre ; les zones à flouter
 * sont toujours gardées (même photo hors sujet).
 */
export function interpreterAnalyse(sortie: unknown): AnalysePhoto {
  const o = (sortie ?? {}) as Record<string, unknown>;
  const zones = (Array.isArray(o.zones) ? o.zones : [])
    .map(nettoyerZone)
    .filter((z): z is ZonePhoto => z !== null)
    .slice(0, ANALYSE_ZONES_MAX);
  const typeBrut = typeof o.type === "string" ? o.type : "";
  const typeConnu = (SIGNALABLE_TYPES as string[]).includes(typeBrut) ? (typeBrut as TypeSignalable) : null;
  const sure = o.confiance === "haute" || o.confiance === "moyenne";
  const type = o.evenement === true && sure ? typeConnu : null;
  return { type, description: type ? nettoyerDescription(o.description) : null, zones };
}

/** Réponse du serveur relue par le téléphone (même nettoyage, rien de confiance). */
export function lireReponseAnalyse(brut: unknown): AnalysePhoto | null {
  if (!brut || typeof brut !== "object") return null;
  const o = brut as Record<string, unknown>;
  const zones = (Array.isArray(o.zones) ? o.zones : [])
    .map(nettoyerZone)
    .filter((z): z is ZonePhoto => z !== null)
    .slice(0, ANALYSE_ZONES_MAX);
  const type =
    typeof o.type === "string" && (SIGNALABLE_TYPES as string[]).includes(o.type) ? (o.type as TypeSignalable) : null;
  return { type, description: type ? nettoyerDescription(o.description) : null, zones };
}

// Image envoyée à l'IA : JPEG en base64 (préparé sur le téléphone : réduit,
// visages floutés, sans métadonnées). ~1,5 Mo au plus une fois encodé.
export const IMAGE_BASE64_MAX = 1_500_000;

/** L'image reçue est-elle bien un JPEG en base64, de taille raisonnable ? */
export function imageValide(base64: unknown): base64 is string {
  if (typeof base64 !== "string") return false;
  if (base64.length < 100 || base64.length > IMAGE_BASE64_MAX) return false;
  // Début d'un JPEG (FF D8 FF) encodé en base64.
  if (!base64.startsWith("/9j/")) return false;
  return /^[A-Za-z0-9+/]+={0,2}$/.test(base64);
}
