// Vigie NC Pro · publier un point officiel (écran /pro, décision de Patrice
// du 08/12/2026). Une commune (ou l'équipe) met elle-même un point sur la
// carte, tout de suite « Vérifié · <commune> ». Logique pure, testée par
// tests/pro.test.ts.
// ⚠️ Limites alignées sur moderation_publier_officiel dans supabase/schema.sql
// (durée 1 à 168 h, lieu 80, description 200, source 60).

import { ajouterJours, aujourdhuiNoumea, CHANTIER_JOURS_MAX, libelleFinChantier } from "./chantier";
import { ALERT_TYPES, type Perimetre, type ReportType } from "./types";

export const PRO_LIEU_MAX = 80;
export const PRO_DESCRIPTION_MAX = 200;
export const PRO_SOURCE_MAX = 60;
export const PRO_DUREE_MAX_H = 168;

export type PublicationType = Exclude<ReportType, "sos">;
export type DureeId = "6h" | "24h" | "3j" | "7j" | "fin";

export interface DureeChoix {
  id: DureeId;
  label: string;
  /** null : date de fin (travaux seulement) */
  heures: number | null;
}

export const DUREES: DureeChoix[] = [
  { id: "6h", label: "6 h", heures: 6 },
  { id: "24h", label: "24 h", heures: 24 },
  { id: "3j", label: "3 jours", heures: 72 },
  { id: "7j", label: "7 jours", heures: PRO_DUREE_MAX_H },
  { id: "fin", label: "Date de fin", heures: null },
];

/** La date de fin n'existe que pour les travaux (comme les chantiers). */
export function dureesPour(type: PublicationType | null): DureeChoix[] {
  return type === "travaux" ? DUREES : DUREES.filter((d) => d.id !== "fin");
}

/** Durée proposée d'office : courte pour ce qui passe vite, longue pour les chantiers. */
export function dureeParDefaut(type: PublicationType | null): DureeId {
  if (type === "travaux") return "7j";
  if (type === "chaussee_degradee") return "3j";
  if (type === "trafic_dense" || type === "meteo" || type === "accident") return "6h";
  return "24h";
}

/** La durée choisie est-elle permise pour ce type ? Sinon, celle d'office. */
export function dureeValide(type: PublicationType | null, duree: DureeId): DureeId {
  return dureesPour(type).some((d) => d.id === duree) ? duree : dureeParDefaut(type);
}

/** Les dangers (même liste que les alertes) peuvent prévenir les abonnés autour. */
export function peutPrevenir(type: PublicationType | null): boolean {
  return type !== null && ALERT_TYPES.includes(type);
}

/**
 * Nom montré au public après « Vérifié · ». Agent d'une commune : le nom de
 * sa commune (la base le choisit aussi, jamais l'écran). Équipe : sa saisie.
 */
export function sourcePublique(perimetre: Perimetre | null, saisie: string): string | null {
  const s = (perimetre ? perimetre.nom : saisie).trim().slice(0, PRO_SOURCE_MAX);
  return s.length >= 2 ? s : null;
}

/** « Ville du Mont-Dore » → « Mont-Dore » ; « Commune de Païta » → « Païta ». */
export function nomCommune(perimetre: Perimetre | null): string | null {
  if (!perimetre) return null;
  const n = perimetre.nom
    .replace(/^(?:ville|commune|mairie|municipalit[ée])\s+(?:de\s+la\s+|de\s+l['’]|du\s+|des\s+|de\s+|d['’])?/i, "")
    .trim();
  return n || perimetre.nom;
}

/**
 * Recherches à essayer pour placer le lieu, de la plus précise à la plus
 * large : le lieu avec la commune d'abord (« Radier de la Tamoa, Païta »).
 * Seul le nom du lieu part vers le service de cartes, jamais un texte collé.
 */
export function requetesLieu(lieu: string, perimetre: Perimetre | null, autres: string[] = []): string[] {
  const l = lieu.trim().replace(/\s+/g, " ").slice(0, PRO_LIEU_MAX);
  const commune = nomCommune(perimetre);
  const liste: string[] = [];
  const ajouter = (q: string | null | undefined) => {
    const t = (q ?? "").trim();
    if (t.length >= 2 && !liste.some((x) => x.toLowerCase() === t.toLowerCase())) liste.push(t);
  };
  if (l && commune && !l.toLowerCase().includes(commune.toLowerCase())) ajouter(`${l}, ${commune}`);
  ajouter(l);
  for (const a of autres) {
    if (commune && !a.toLowerCase().includes(commune.toLowerCase())) ajouter(`${a}, ${commune}`);
    ajouter(a);
  }
  return liste.slice(0, 4);
}

export interface Brouillon {
  type: PublicationType | null;
  position: { lat: number; lng: number } | null;
  dansCommune: boolean;
  lieu: string;
  description: string;
  duree: DureeId;
  /** AAAA-MM-JJ, si duree = "fin" */
  fin: string;
  source: string | null;
}

/** Ce qui manque avant de publier (null = prêt). Mêmes règles que la base. */
export function manque(b: Brouillon, now: Date = new Date()): string | null {
  if (!b.type) return "Choisis ce qui se passe.";
  if (!b.position) return "Place le point sur la carte.";
  if (!b.dansCommune) return "Le point est en dehors de ta commune : déplace-le.";
  if (b.lieu.trim().length < 2) return "Écris le nom du lieu (route, radier, quartier…).";
  if (b.description.trim().length > PRO_DESCRIPTION_MAX) return `Les précisions font plus de ${PRO_DESCRIPTION_MAX} caractères.`;
  if (!b.source) return "Écris la source (ex. : Réseau routier).";
  if (b.type === "travaux" && b.duree === "fin") {
    const aujourdhui = aujourdhuiNoumea(now);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(b.fin)) return "Choisis la date de fin.";
    if (b.fin < aujourdhui || b.fin > ajouterJours(aujourdhui, CHANTIER_JOURS_MAX)) {
      return "Choisis une date de fin entre aujourd'hui et dans 6 mois.";
    }
  }
  return null;
}

/** Heures envoyées à la base, ou null pour une date de fin. */
export function heuresDe(type: PublicationType | null, duree: DureeId): number | null {
  const d = DUREES.find((x) => x.id === dureeValide(type, duree));
  return d?.heures ?? null;
}

const heureNoumea = new Intl.DateTimeFormat("fr-FR", { timeZone: "Pacific/Noumea", hour: "2-digit", minute: "2-digit" });
const jourNoumea = new Intl.DateTimeFormat("fr-FR", { timeZone: "Pacific/Noumea", day: "numeric", month: "short" });

/** « jusqu'à 14:05 », « jusqu'au 10 déc. à 14:05 », « jusqu'au 15 déc. » (chantier), « terminé ». */
export function libelleJusqua(
  p: { expiresAt: string; finAnnoncee: string | null; actif: boolean },
  now: Date = new Date(),
): string {
  if (!p.actif) return "terminé";
  if (p.finAnnoncee) return libelleFinChantier(p.finAnnoncee, now);
  const fin = new Date(p.expiresAt);
  const memeJour = aujourdhuiNoumea(fin) === aujourdhuiNoumea(now);
  return memeJour
    ? `jusqu'à ${heureNoumea.format(fin)}`
    : `jusqu'au ${jourNoumea.format(fin)} à ${heureNoumea.format(fin)}`;
}

/** Phrase de confirmation après la publication. */
export function messagePublie(resultat: "cree" | "verifie_existant", source: string): string {
  return resultat === "verifie_existant"
    ? `Des habitants l'avaient déjà signalé : il est maintenant « Vérifié · ${source} », sans doublon.`
    : `Il est sur la carte, « Vérifié · ${source} ».`;
}
