// Espace Pro des organisations (/org/<slug>) : logique pure du TABLEAU DE
// BORD et du POINT DE SITUATION (maquettes « B » et « C » choisies par
// Patrice le 10/12/2026). Sans dépendance, testée par tests/org-tableau.test.ts.
//
// Règles produit tenues ici (testées) :
//   - jamais « route libre », « calme », « dégagé », « sûr » : on dit
//     seulement ce qui est signalé (« Rien de signalé ») ;
//   - jamais « confirmé » au nombre : « Signalé », « Plusieurs
//     signalements », « Vérifié » (source officielle seulement) ;
//   - aucun chiffre inventé : tout vient des signalements, des publications
//     et des annonces lus dans la base.

import { getReliability } from "./reliability";
import {
  ANNONCE_NIVEAU_LABELS,
  REPORT_TYPE_CATEGORY,
  REPORT_TYPE_LABELS,
  type AnnonceNiveau,
  type Category,
  type Report,
  type ReportType,
} from "./types";

const FUSEAU = "Pacific/Noumea";

/** Ce dont le tableau a besoin d'un point de la carte publique. */
export type PointPublic = Pick<
  Report,
  | "id"
  | "type"
  | "lat"
  | "lng"
  | "createdAt"
  | "confirmations"
  | "infirmations"
  | "officialSource"
  | "relaySource"
  | "place"
  | "description"
  | "endDate"
>;

/** Gravité d'affichage : les dangers d'abord, puis la météo (inondations), puis les perturbations. */
export const ORDRE_CATEGORIE: Record<Category, number> = { danger: 0, meteo: 1, perturbation: 2 };

export function categorie(type: ReportType): Category {
  return REPORT_TYPE_CATEGORY[type] ?? "perturbation";
}

export function estVerifie(p: Pick<Report, "officialSource">): boolean {
  return Boolean(p.officialSource && p.officialSource.trim());
}

const temps = (iso: string) => new Date(iso).getTime() || 0;

/**
 * Point de situation : du plus grave au moins grave (catégorie), puis
 * les vérifiés, puis plusieurs signalements, puis le plus récent.
 */
export function trierParGravite<T extends PointPublic>(points: T[]): T[] {
  const fiab = (p: T) => {
    const n = getReliability(p).level;
    return n === "verifie" ? 0 : n === "plusieurs" ? 1 : 2;
  };
  return [...points].sort(
    (a, b) =>
      ORDRE_CATEGORIE[categorie(a.type)] - ORDRE_CATEGORIE[categorie(b.type)] ||
      fiab(a) - fiab(b) ||
      temps(b.createdAt) - temps(a.createdAt),
  );
}

/**
 * « À vérifier » : signalements des habitants pas encore vérifiés, les
 * plus graves d'abord, et dans une même catégorie celui qui attend depuis
 * le plus longtemps.
 */
export function aVerifier<T extends PointPublic>(points: T[]): T[] {
  return points
    .filter((p) => !estVerifie(p))
    .sort(
      (a, b) =>
        ORDRE_CATEGORIE[categorie(a.type)] - ORDRE_CATEGORIE[categorie(b.type)] || temps(a.createdAt) - temps(b.createdAt),
    );
}

export function compterParCategorie(points: Pick<Report, "type">[]): Record<Category, number> {
  const c: Record<Category, number> = { danger: 0, perturbation: 0, meteo: 0 };
  for (const p of points) c[categorie(p.type)] += 1;
  return c;
}

/** Minutes d'attente du plus ancien signalement non vérifié (null : aucun). */
export function attenteMaxMin(points: PointPublic[], maintenant = Date.now()): number | null {
  const enAttente = points.filter((p) => !estVerifie(p));
  if (enAttente.length === 0) return null;
  const plusAncien = Math.min(...enAttente.map((p) => temps(p.createdAt)));
  return Math.max(0, Math.round((maintenant - plusAncien) / 60_000));
}

/** « 25 min », « 1 h 27 », « 2 j » */
export function dureeCourte(minutes: number): string {
  const m = Math.max(0, Math.round(minutes));
  if (m < 60) return `${m} min`;
  if (m < 24 * 60) {
    const h = Math.floor(m / 60);
    const r = m % 60;
    return r ? `${h} h ${String(r).padStart(2, "0")}` : `${h} h`;
  }
  return `${Math.round(m / (24 * 60))} j`;
}

/** Statut affiché d'un point : « Vérifié · Ville de Païta », « Plusieurs signalements », « Signalé », « Relayé ». */
export function statutPoint(p: PointPublic): { libelle: string; verifie: boolean } {
  if (estVerifie(p)) return { libelle: `Vérifié · ${p.officialSource!.trim()}`, verifie: true };
  return { libelle: getReliability(p).label, verifie: false };
}

/** « Signalé 1 fois », « Signalé 4 fois » ; relayé : pas encore vu sur place. */
export function detailSignalements(p: PointPublic): string {
  const r = getReliability(p);
  if (r.people === 0) return "Relayé, pas encore vu sur place";
  return `Signalé ${r.people} fois`;
}

function parties(maintenant: Date): Record<string, string> {
  const o: Record<string, string> = {};
  for (const x of new Intl.DateTimeFormat("fr-FR", {
    timeZone: FUSEAU,
    weekday: "long",
    day: "numeric",
    month: "long",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(maintenant)) {
    o[x.type] = x.value;
  }
  return o;
}

/** Heure de Nouméa « 07:42 ». */
export function heureNoumea(iso: string | Date): string {
  const p = parties(typeof iso === "string" ? new Date(iso) : iso);
  return `${p.hour}:${p.minute}`;
}

/** « 7 h 42 », pour les phrases. */
export function heureEnLettres(iso: string | Date): string {
  const p = parties(typeof iso === "string" ? new Date(iso) : iso);
  return `${Number(p.hour)} h ${p.minute}`;
}

/** « jeudi 10 décembre » (Nouméa). */
export function dateLongue(maintenant = new Date()): string {
  const p = parties(maintenant);
  return `${p.weekday} ${p.day} ${p.month}`;
}

/** Jour de Nouméa « 2026-12-10 ». */
export function jourDe(iso: string | Date): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: FUSEAU }).format(typeof iso === "string" ? new Date(iso) : iso);
}

/** « Depuis 7 h 42 » (aujourd'hui), « Depuis hier, 15 h 05 », « Depuis le 2 décembre » (Nouméa). */
export function depuis(iso: string, maintenant = new Date()): string {
  const jour = jourDe(iso);
  if (jour === jourDe(maintenant)) return `Depuis ${heureEnLettres(iso)}`;
  if (jour === jourDe(new Date(maintenant.getTime() - 86_400_000))) return `Depuis hier, ${heureEnLettres(iso)}`;
  const p = parties(new Date(iso));
  return `Depuis le ${p.day} ${p.month}`;
}

/** « ce matin », « cet après-midi », « ce soir », « cette nuit » (heure de Nouméa). */
export function momentDeLaJournee(maintenant = new Date()): string {
  const h = Number(parties(maintenant).hour);
  if (h >= 5 && h < 12) return "ce matin";
  if (h >= 12 && h < 18) return "cet après-midi";
  if (h >= 18 && h < 22) return "ce soir";
  return "cette nuit";
}

export type ZoneSituation = { genre: "commune" | "province"; nom: string } | null;

/** « à Païta », « dans la Province Sud », « en Nouvelle-Calédonie ». */
export function lieuSituation(zone: ZoneSituation): string {
  if (!zone) return "en Nouvelle-Calédonie";
  return zone.genre === "commune" ? `à ${zone.nom}` : `dans la ${zone.nom}`;
}

/** Titre du point de situation : « Situation ce matin à Païta ». */
export function titreSituation(zone: ZoneSituation, maintenant = new Date()): string {
  return `Situation ${momentDeLaJournee(maintenant)} ${lieuSituation(zone)}`;
}

function nombre(n: number, un: string, plusieurs: string): string {
  return `${n} ${n > 1 ? plusieurs : un}`;
}

function enListe(morceaux: string[]): string {
  if (morceaux.length <= 1) return morceaux.join("");
  return `${morceaux.slice(0, -1).join(", ")} et ${morceaux[morceaux.length - 1]}`;
}

/**
 * Résumé en une ou deux phrases. Dit ce qui est signalé, et ce qui est
 * vérifié ; jamais que la route est libre ou que tout est calme.
 */
export function resumeSituation(c: {
  comptes: Record<Category, number>;
  verifies: number;
  genre: "commune" | "province" | null;
}): string {
  const zone = c.genre === "commune" ? "dans la commune" : c.genre === "province" ? "dans la province" : "en Calédonie";
  const total = c.comptes.danger + c.comptes.perturbation + c.comptes.meteo;
  if (total === 0) return `Rien de signalé ${zone} en ce moment.`;
  const morceaux: string[] = [];
  if (c.comptes.danger) morceaux.push(nombre(c.comptes.danger, "danger", "dangers"));
  if (c.comptes.meteo) morceaux.push(nombre(c.comptes.meteo, "info météo", "infos météo"));
  if (c.comptes.perturbation) morceaux.push(nombre(c.comptes.perturbation, "perturbation", "perturbations"));
  const debut = `${zone[0].toUpperCase()}${zone.slice(1)}, en ce moment : ${enListe(morceaux)}.`;
  const v = Math.min(c.verifies, total);
  let suite: string;
  if (v === 0) suite = "Aucun point n'est encore vérifié par une source officielle : ce sont des signalements d'habitants.";
  else if (v === total) suite = total > 1 ? "Tous sont vérifiés par une source officielle." : "Il est vérifié par une source officielle.";
  else
    suite = `${nombre(v, "point est vérifié", "points sont vérifiés")} par une source officielle ; les autres viennent des habitants et ne sont pas encore vérifiés.`;
  return `${debut} ${suite}`;
}

/** Numéros des points dans l'ordre de la liste (1, 2, 3…), pour la carte. */
export function numeroter(points: { id: string }[]): Record<string, number> {
  const n: Record<string, number> = {};
  points.forEach((p, i) => {
    n[p.id] = i + 1;
  });
  return n;
}

export interface PublicationJournal {
  type: ReportType;
  lieu: string | null;
  publie_le: string;
}

export interface AnnonceJournal {
  niveau: AnnonceNiveau;
  created_at: string;
  retiree_at: string | null;
}

export interface EntreeJournal {
  heure: string;
  quand: number;
  texte: string;
}

/**
 * « Ce que la commune a fait aujourd'hui » : points publiés et annonces
 * publiées ou retirées depuis minuit (heure de Nouméa), dans l'ordre. Sans
 * le nom des membres : le point de situation est fait pour être imprimé.
 */
export function journalDuJour(
  publications: PublicationJournal[],
  annonces: AnnonceJournal[],
  maintenant = new Date(),
): EntreeJournal[] {
  const jour = jourDe(maintenant);
  const e: EntreeJournal[] = [];
  const ajouter = (iso: string, texte: string) => {
    if (jourDe(iso) !== jour) return;
    e.push({ heure: heureNoumea(iso), quand: temps(iso), texte });
  };
  for (const p of publications) {
    ajouter(p.publie_le, `${REPORT_TYPE_LABELS[p.type] ?? "Point"}${p.lieu ? ` · ${p.lieu}` : ""} : publié « Vérifié » sur la carte`);
  }
  for (const a of annonces) {
    const n = ANNONCE_NIVEAU_LABELS[a.niveau] ?? "Info";
    ajouter(a.created_at, `Annonce « ${n} » publiée pour les habitants`);
    if (a.retiree_at) ajouter(a.retiree_at, `Annonce « ${n} » retirée`);
  }
  return e.sort((a, b) => a.quand - b.quand);
}

/** Libellé « 6 en cours » du compteur principal selon la zone. */
export function libelleZoneCourte(genre: "commune" | "province" | null): string {
  return genre === "commune" ? "dans la commune" : genre === "province" ? "dans la province" : "en Calédonie";
}
