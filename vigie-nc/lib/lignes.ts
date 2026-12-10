// Lignes d'un transporteur (démonstration SMTI · réseau Raï, décision de
// Patrice du 10/12/2026 ; prévu pour le pilote) : ce qui est signalé le
// long de chaque ligne, dans l'ordre de la route, et le message proposé aux
// voyageurs. Logique pure, testée par tests/lignes.test.ts.
//
// Règles produit : jamais « route libre » ni « ligne dégagée » (seulement
// « Rien de signalé »), jamais « confirmé ».

import { longueurLigne, positionSurLigne, type Point } from "./trajet";
import { ALERT_TYPES, REPORT_TYPE_LABELS, type ReportType } from "./types";

/** Couloir autour du tracé (même largeur que le trajet favori). */
export const LIGNE_COULOIR_M = 300;

export interface SurLigne<T> {
  point: T;
  /** Distance depuis le départ de la ligne, en km (arrondie à 1 km). */
  km: number;
  danger: boolean;
}

/** Points à moins de `couloirM` du tracé, dans l'ordre de la route. */
export function pointsSurLigne<T extends { lat: number; lng: number; type: ReportType }>(
  points: T[],
  trace: Point[],
  couloirM = LIGNE_COULOIR_M,
): SurLigne<T>[] {
  const r: (SurLigne<T> & { m: number })[] = [];
  for (const p of points) {
    const { distanceM, positionM } = positionSurLigne({ lat: p.lat, lng: p.lng }, trace);
    if (distanceM <= couloirM) {
      r.push({ point: p, km: Math.round(positionM / 1000), m: positionM, danger: ALERT_TYPES.includes(p.type) });
    }
  }
  return r.sort((a, b) => a.m - b.m).map(({ point, km, danger }) => ({ point, km, danger }));
}

export type NiveauLigne = "rien" | "surveiller" | "danger";

export function niveauLigne(items: { danger: boolean }[]): NiveauLigne {
  if (items.some((i) => i.danger)) return "danger";
  return items.length ? "surveiller" : "rien";
}

/** « Rien de signalé », « 1 point à surveiller », « 2 dangers · 1 à surveiller ». */
export function texteEtatLigne(items: { danger: boolean }[]): string {
  const d = items.filter((i) => i.danger).length;
  const a = items.length - d;
  if (items.length === 0) return "Rien de signalé";
  const morceaux: string[] = [];
  if (d) morceaux.push(`${d} danger${d > 1 ? "s" : ""}`);
  if (a) morceaux.push(d ? `${a} à surveiller` : `${a} point${a > 1 ? "s" : ""} à surveiller`);
  return morceaux.join(" · ");
}

/** Longueur du tracé en km (arrondie). */
export function longueurKm(trace: Point[]): number {
  return Math.round(longueurLigne(trace) / 1000);
}

export type TypeMessage = "retard" | "deviation" | "arret" | "suspendue" | "info";

/** Lieu court : « La Foa » pour « RT1, La Foa ». */
export function lieuCourt(lieu: string | null | undefined): string | null {
  if (!lieu) return null;
  const morceaux = lieu.split(",").map((m) => m.trim()).filter(Boolean);
  return morceaux[morceaux.length - 1] ?? null;
}

/**
 * Message proposé aux voyageurs de la ligne, à partir du premier danger
 * signalé (l'opérateur le relit et le corrige avant d'envoyer).
 */
export function messagePropose(
  type: TypeMessage,
  ligne: string,
  probleme: { type: ReportType; lieu: string | null } | null,
): string {
  const cause = probleme
    ? `${REPORT_TYPE_LABELS[probleme.type].toLowerCase()} signalé${lieuCourt(probleme.lieu) ? ` à ${lieuCourt(probleme.lieu)}` : ""}`
    : null;
  switch (type) {
    case "retard":
      return `Ligne ${ligne} : retard possible de 20 à 30 min${cause ? ` (${cause})` : ""}. Merci de votre patience.`;
    case "deviation":
      return `Ligne ${ligne} : déviation en cours${cause ? ` (${cause})` : ""}. Certains arrêts peuvent être déplacés.`;
    case "arret":
      return `Ligne ${ligne} : un arrêt n'est pas desservi pour le moment${cause ? ` (${cause})` : ""}.`;
    case "suspendue":
      return `Ligne ${ligne} : circulation suspendue${cause ? ` (${cause})` : ""}. Nous vous informons dès la reprise.`;
    default:
      return `Ligne ${ligne} : ${cause ? `${cause}, ` : ""}restez attentifs aux messages du réseau.`;
  }
}

export const MESSAGE_VOYAGEURS_MAX = 200;
