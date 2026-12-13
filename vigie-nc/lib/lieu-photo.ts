// Vigie NC Organisations : l'IA lit une photo SANS position GPS et propose
// des noms à chercher (panneau de rue, enseigne, école, numéro de route).
// Décision de Patrice du 13/12/2026, espaces payants. L'IA ne donne JAMAIS
// de coordonnées : la position vient d'OpenStreetMap (lib/recherche-rue.ts)
// et l'agent choisit. Partagé serveur/téléphone, logique pure, testée dans
// tests/lieu-photo.test.ts.

export type GenreIndice = "rue" | "route" | "enseigne" | "batiment" | "lieu";

export interface IndiceLieu {
  texte: string;
  genre: GenreIndice;
}

export const INDICES_MAX = 4;
export const INDICE_TEXTE_MAX = 80;
/** Recherches lancées au plus après une lecture (une par seconde). */
export const RECHERCHES_MAX = 3;

const GENRES: readonly GenreIndice[] = ["rue", "route", "enseigne", "batiment", "lieu"];

/**
 * Nettoie un texte lu par l'IA : une ligne, longueur limitée, ni lien, ni
 * adresse e-mail, ni numéro de téléphone (on cherche un lieu, pas une
 * personne). null si rien d'utilisable.
 */
export function nettoyerIndice(brut: unknown): string | null {
  if (typeof brut !== "string") return null;
  const t = brut.replace(/[\u0000-\u001f]+/g, " ").replace(/\s+/g, " ").trim();
  if (t.length < 3 || t.length > INDICE_TEXTE_MAX) return null;
  if (/https?:|www\.|@/i.test(t)) return null;
  if (/\d[\d .-]{5,}\d/.test(t)) return null;
  if (!/\p{L}{2}/u.test(t)) return null;
  return t;
}

/** Lit la réponse de l'IA (serveur) ou de notre route (téléphone). */
export function lireIndices(sortie: unknown): IndiceLieu[] {
  const liste = (sortie && typeof sortie === "object" ? (sortie as { indices?: unknown }).indices : null) ?? [];
  if (!Array.isArray(liste)) return [];
  const out: IndiceLieu[] = [];
  for (const i of liste) {
    if (!i || typeof i !== "object") continue;
    const texte = nettoyerIndice((i as { texte?: unknown }).texte);
    const g = (i as { genre?: unknown }).genre;
    const genre = GENRES.includes(g as GenreIndice) ? (g as GenreIndice) : "lieu";
    if (!texte || out.some((x) => x.texte.toLowerCase() === texte.toLowerCase())) continue;
    out.push({ texte, genre });
    if (out.length >= INDICES_MAX) break;
  }
  return out;
}

/** Ordre des recherches : les rues et routes d'abord (plus précises), puis le reste. */
export function requetesIndices(indices: IndiceLieu[]): string[] {
  const rang: Record<GenreIndice, number> = { rue: 0, route: 1, batiment: 2, enseigne: 3, lieu: 4 };
  return [...indices]
    .sort((a, b) => rang[a.genre] - rang[b.genre])
    .map((i) => i.texte)
    .slice(0, RECHERCHES_MAX);
}

/** Phrase montrée à l'agent : « L'IA a lu : « Rue Jules Ferry », « Pharmacie du Pont ». » */
export function phraseIndices(indices: IndiceLieu[]): string {
  if (indices.length === 0) return "L'IA n'a lu aucun nom de rue ni d'enseigne sur cette photo.";
  return `L'IA a lu : ${indices.map((i) => `« ${i.texte} »`).join(", ")}.`;
}
