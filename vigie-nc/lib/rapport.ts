// Vigie NC Organisations : RAPPORT DU TERRITOIRE (décision de Patrice du
// 13/12/2026, formule Pro, ouvert pendant l'essai). Logique pure, partagée
// serveur / téléphone, testée dans tests/rapport.test.ts.
//
// Les chiffres viennent TOUJOURS de la base (org_rapport_donnees,
// migration 17) ; l'IA ne fait que les mettre en phrases (texte). L'écran
// affiche les chiffres depuis `donnees`, jamais depuis le texte de l'IA.

import { REPORT_TYPE_LABELS, type ReportType } from "./types";

export type GenreRapport = "semaine" | "situation";

export interface CategorieRapport {
  type: string;
  n: number;
  avant: number;
}
export interface EndroitRepete {
  type: string;
  lieu: string | null;
  /** jours différents */
  fois: number;
  signalements: number;
  derniere: string;
}
export interface DangerEnCours {
  type: string;
  lieu: string | null;
  depuis: string;
  niveau: "verifie" | "plusieurs" | "relaye" | "signale";
}
export interface ChantierRapport {
  lieu: string | null;
  fin: string | null;
  source: string | null;
}
export interface DonneesRapport {
  territoire: string | null;
  debut: string;
  fin: string;
  total: number;
  total_avant: number;
  categories: CategorieRapport[];
  repetes: EndroitRepete[];
  en_cours: DangerEnCours[];
  chantiers: ChantierRapport[];
  publications: number;
  annonces: number;
  prives_ouverts: number;
}

/** Ce que l'IA écrit (chaque texte est filtré côté serveur). */
export interface TexteRapport {
  resume: string;
  points: string[];
  priorites: { lieu: string; raison: string }[];
  annonce: string | null;
}

export const RESUME_RAPPORT_MAX = 700;
export const POINT_MAX = 240;
export const POINTS_MAX = 6;
export const PRIORITES_MAX = 8;
export const ANNONCE_RAPPORT_MAX = 280;

/**
 * La formule comprend-elle le rapport ? Essai, pilote, ou Pro / Entreprise
 * payé. ⚠️ Aligné sur org_rapport_inclus (migration 17).
 */
export function rapportInclus(plan: string | null | undefined, statut: string | null | undefined, valide: boolean): boolean {
  if (!valide) return false;
  return statut === "essai" || statut === "pilote" || plan === "pro" || plan === "entreprise";
}

function nombre(v: unknown): number {
  return typeof v === "number" && Number.isFinite(v) ? Math.max(0, Math.round(v)) : 0;
}
function texteOuNul(v: unknown, max = 80): string | null {
  return typeof v === "string" && v.trim() ? v.replace(/\s+/g, " ").trim().slice(0, max) : null;
}
function liste<T>(v: unknown, lire: (o: Record<string, unknown>) => T | null, max: number): T[] {
  if (!Array.isArray(v)) return [];
  const out: T[] = [];
  for (const x of v) {
    if (!x || typeof x !== "object") continue;
    const r = lire(x as Record<string, unknown>);
    if (r) out.push(r);
    if (out.length >= max) break;
  }
  return out;
}

const NIVEAUX = ["verifie", "plusieurs", "relaye", "signale"] as const;

/** Lit les chiffres renvoyés par la base (jamais de confiance aveugle). */
export function lireDonnees(v: unknown): DonneesRapport | null {
  if (!v || typeof v !== "object") return null;
  const o = v as Record<string, unknown>;
  if (typeof o.debut !== "string" || typeof o.fin !== "string") return null;
  return {
    territoire: texteOuNul(o.territoire),
    debut: o.debut,
    fin: o.fin,
    total: nombre(o.total),
    total_avant: nombre(o.total_avant),
    categories: liste(o.categories, (c) => (typeof c.type === "string" ? { type: c.type, n: nombre(c.n), avant: nombre(c.avant) } : null), 20),
    repetes: liste(
      o.repetes,
      (r) =>
        typeof r.type === "string"
          ? { type: r.type, lieu: texteOuNul(r.lieu), fois: nombre(r.fois), signalements: nombre(r.signalements), derniere: String(r.derniere ?? "") }
          : null,
      8,
    ),
    en_cours: liste(
      o.en_cours,
      (e) =>
        typeof e.type === "string"
          ? {
              type: e.type,
              lieu: texteOuNul(e.lieu),
              depuis: String(e.depuis ?? ""),
              niveau: (NIVEAUX as readonly string[]).includes(String(e.niveau)) ? (e.niveau as DangerEnCours["niveau"]) : "signale",
            }
          : null,
      15,
    ),
    chantiers: liste(o.chantiers, (c) => ({ lieu: texteOuNul(c.lieu), fin: texteOuNul(c.fin, 10), source: texteOuNul(c.source) }), 15),
    publications: nombre(o.publications),
    annonces: nombre(o.annonces),
    prives_ouverts: nombre(o.prives_ouverts),
  };
}

export function libelleType(type: string): string {
  return REPORT_TYPE_LABELS[type as ReportType] ?? "Autre";
}

/** Libellés de fiabilité : jamais « confirmé » au nombre (règle du 06/11/2026). */
export function libelleNiveau(n: DangerEnCours["niveau"]): string {
  return { verifie: "Vérifié", plusieurs: "Plusieurs signalements", relaye: "Relayé", signale: "Signalé" }[n];
}

const NOUMEA = "Pacific/Noumea";

export function dateCourte(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  return d.toLocaleDateString("fr-FR", { timeZone: NOUMEA, day: "numeric", month: "long" });
}
export function heureCourte(iso: string): string {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  return d.toLocaleTimeString("fr-FR", { timeZone: NOUMEA, hour: "2-digit", minute: "2-digit" });
}

/** « Semaine du 7 au 13 décembre » ou « Point de situation · 13 décembre, 6 h → 12 h ». */
export function titreRapport(genre: GenreRapport, debut: string, fin: string): string {
  if (genre === "situation") return `Point de situation · ${dateCourte(fin)}, ${heureCourte(debut)} → ${heureCourte(fin)}`;
  const a = dateCourte(debut);
  const b = dateCourte(fin);
  // Même mois : « du 7 au 14 décembre ».
  const memeMois = a.split(" ")[1] && a.split(" ")[1] === b.split(" ")[1];
  return `Semaine du ${memeMois ? a.split(" ")[0] : a} au ${b}`;
}

/** « +3 par rapport à la période d'avant », « autant que… », « −2… ». */
export function variation(n: number, avant: number, genre: GenreRapport): string {
  const d = n - avant;
  if (d === 0) return genre === "semaine" ? "autant que la semaine d'avant" : "autant que les 6 heures d'avant";
  return `${d > 0 ? "+" : "−"}${Math.abs(d)} par rapport ${genre === "semaine" ? "à la semaine d'avant" : "aux 6 heures d'avant"}`;
}

// Un lieu ne peut pas fermer la balise et écrire hors de sa place.
function propre(t: string | null): string {
  return (t ?? "lieu non précisé").replace(/[<>]/g, " ").replace(/\s+/g, " ").trim();
}

/** Message envoyé à l'IA : seulement les chiffres et les lieux (exporté pour les essais). */
export function messageRapport(d: DonneesRapport, genre: GenreRapport): string {
  const l: string[] = [];
  l.push(`<rapport genre="${genre === "semaine" ? "semaine" : "point de situation (6 dernières heures)"}">`);
  l.push(`Territoire : ${propre(d.territoire)}`);
  l.push(`Période : du ${dateCourte(d.debut)} ${heureCourte(d.debut)} au ${dateCourte(d.fin)} ${heureCourte(d.fin)} (heure de Nouméa)`);
  l.push(`Signalements sur la période : ${d.total} (période d'avant de même durée : ${d.total_avant})`);
  for (const c of d.categories) l.push(`- ${libelleType(c.type)} : ${c.n} (avant : ${c.avant})`);
  l.push("Endroits qui reviennent (90 derniers jours, même type à moins de 400 m) :");
  if (d.repetes.length === 0) l.push("- aucun");
  for (const r of d.repetes)
    l.push(`- ${libelleType(r.type)}, ${propre(r.lieu)} : ${r.fois} jours différents, ${r.signalements} signalements, dernier le ${dateCourte(r.derniere)}`);
  l.push("Dangers en cours à la fin de la période :");
  if (d.en_cours.length === 0) l.push("- aucun signalé");
  for (const e of d.en_cours)
    l.push(`- ${libelleType(e.type)}, ${propre(e.lieu)}, depuis le ${dateCourte(e.depuis)} ${heureCourte(e.depuis)}, niveau : ${libelleNiveau(e.niveau)}`);
  l.push("Chantiers en cours :");
  if (d.chantiers.length === 0) l.push("- aucun");
  for (const c of d.chantiers)
    l.push(`- ${propre(c.lieu)}${c.fin ? `, fin annoncée le ${dateCourte(c.fin)}` : ""}${c.source ? ` (${propre(c.source)})` : ""}`);
  l.push(`Points publiés par l'espace : ${d.publications} ; annonces : ${d.annonces} ; signalements internes non résolus : ${d.prives_ouverts}`);
  l.push("</rapport>");
  return l.join("\n");
}

/**
 * Lit la réponse de l'IA. `garder` décide si un texte peut être montré
 * (filtres du serveur : jamais « route libre », ni « confirmé », ni
 * numéro, ni lien). Résumé refusé = rapport sans texte (null).
 */
export function lireTexteRapport(sortie: unknown, garder: (t: string) => boolean): TexteRapport | null {
  if (!sortie || typeof sortie !== "object") return null;
  const o = sortie as Record<string, unknown>;
  const net = (v: unknown, max: number): string | null => {
    if (typeof v !== "string") return null;
    const t = v.replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim();
    if (t.length < 3 || t.length > max * 1.2) return null;
    const coupe = t.length > max ? `${t.slice(0, max - 1).replace(/[\s,;:.]+$/, "")}…` : t;
    return garder(coupe) ? coupe : null;
  };
  const resume = net(o.resume, RESUME_RAPPORT_MAX);
  if (!resume) return null;
  const points = (Array.isArray(o.points) ? o.points : [])
    .map((p) => net(p, POINT_MAX))
    .filter((p): p is string => p !== null)
    .slice(0, POINTS_MAX);
  const priorites = (Array.isArray(o.priorites) ? o.priorites : [])
    .map((p) => {
      const x = (p ?? {}) as Record<string, unknown>;
      const lieu = net(x.lieu, 80);
      const raison = net(x.raison, POINT_MAX);
      return lieu && raison ? { lieu, raison } : null;
    })
    .filter((p): p is { lieu: string; raison: string } => p !== null)
    .slice(0, PRIORITES_MAX);
  const annonce = net(o.annonce, ANNONCE_RAPPORT_MAX);
  return { resume, points, priorites, annonce: annonce && annonce.length >= 10 ? annonce : null };
}

/** Lit un texte déjà enregistré (affichage). */
export function lireTexteEnregistre(v: unknown): TexteRapport | null {
  return lireTexteRapport(v, () => true);
}
