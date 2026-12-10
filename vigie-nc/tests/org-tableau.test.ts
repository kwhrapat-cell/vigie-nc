// Tableau de bord et point de situation de l'espace Pro (/org/<slug>).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  aVerifier,
  attenteMaxMin,
  compterParCategorie,
  dateLongue,
  depuis,
  detailSignalements,
  dureeCourte,
  heureEnLettres,
  heureNoumea,
  journalDuJour,
  momentDeLaJournee,
  numeroter,
  resumeSituation,
  statutPoint,
  titreSituation,
  trierParGravite,
  type PointPublic,
} from "../lib/org-tableau";

// 10/12/2026 à 08:45, heure de Nouméa (UTC+11) = 9 décembre 21:45 UTC.
const MAINTENANT = new Date("2026-12-09T21:45:00Z");
const ilYa = (min: number) => new Date(MAINTENANT.getTime() - min * 60_000).toISOString();

function point(id: string, type: PointPublic["type"], min: number, extra: Partial<PointPublic> = {}): PointPublic {
  return {
    id,
    type,
    lat: -22.1,
    lng: 166.3,
    createdAt: ilYa(min),
    confirmations: 0,
    infirmations: 0,
    officialSource: null,
    relaySource: null,
    place: null,
    description: null,
    endDate: null,
    ...extra,
  };
}

const POINTS = [
  point("travaux", "travaux", 600, { officialSource: "Ville de Païta" }),
  point("inond", "inondation", 37, { confirmations: 3 }),
  point("accident", "accident", 11),
  point("coupee", "route_coupee", 63, { officialSource: "Ville de Païta" }),
  point("chaussee", "chaussee_degradee", 900),
  point("arbre", "danger", 87, { confirmations: 1 }),
];

// Mots interdits par les règles de Patrice (route libre, confirmé au nombre).
const INTERDITS = /libre|calme|dégag|sûre?s?\b|sans danger|confirm|personnes/i;

test("tri par gravité : dangers, puis météo, puis perturbations ; vérifiés d'abord", () => {
  assert.deepEqual(
    trierParGravite(POINTS).map((p) => p.id),
    ["coupee", "arbre", "accident", "inond", "travaux", "chaussee"],
  );
});

test("à vérifier : seulement les non vérifiés, les plus graves puis les plus anciens", () => {
  assert.deepEqual(
    aVerifier(POINTS).map((p) => p.id),
    ["arbre", "accident", "inond", "chaussee"],
  );
});

test("comptes par catégorie et attente la plus longue", () => {
  assert.deepEqual(compterParCategorie(POINTS), { danger: 3, perturbation: 2, meteo: 1 });
  assert.equal(attenteMaxMin(POINTS, MAINTENANT.getTime()), 900);
  assert.equal(attenteMaxMin([POINTS[0], POINTS[3]], MAINTENANT.getTime()), null);
});

test("durées courtes", () => {
  assert.equal(dureeCourte(11), "11 min");
  assert.equal(dureeCourte(87), "1 h 27");
  assert.equal(dureeCourte(120), "2 h");
  assert.equal(dureeCourte(3 * 24 * 60), "3 j");
});

test("statut : Vérifié avec la source, sinon le niveau de fiabilité, jamais « confirmé »", () => {
  assert.deepEqual(statutPoint(POINTS[3]), { libelle: "Vérifié · Ville de Païta", verifie: true });
  assert.equal(statutPoint(POINTS[1]).libelle, "Plusieurs signalements");
  assert.equal(statutPoint(POINTS[2]).libelle, "Signalé");
  assert.equal(detailSignalements(POINTS[1]), "Signalé 4 fois");
  assert.equal(detailSignalements(POINTS[2]), "Signalé 1 fois");
  const relaye = point("r", "accident", 5, { relaySource: "facebook" as PointPublic["relaySource"] });
  assert.equal(detailSignalements(relaye), "Relayé, pas encore vu sur place");
  for (const p of POINTS) assert.doesNotMatch(`${statutPoint(p).libelle} ${detailSignalements(p)}`, INTERDITS);
});

test("heures et date de Nouméa", () => {
  assert.equal(heureNoumea(MAINTENANT), "08:45");
  assert.equal(heureEnLettres(ilYa(63)), "7 h 42");
  assert.equal(dateLongue(MAINTENANT), "jeudi 10 décembre");
});

test("depuis : l'heure aujourd'hui, « hier », sinon la date", () => {
  assert.equal(depuis(ilYa(63), MAINTENANT), "Depuis 7 h 42");
  assert.equal(depuis(ilYa(17 * 60 + 40), MAINTENANT), "Depuis hier, 15 h 05");
  assert.equal(depuis(ilYa(8 * 24 * 60), MAINTENANT), "Depuis le 2 décembre");
});

test("moment de la journée (heure de Nouméa)", () => {
  assert.equal(momentDeLaJournee(MAINTENANT), "ce matin");
  assert.equal(momentDeLaJournee(new Date("2026-12-10T03:00:00Z")), "cet après-midi"); // 14:00
  assert.equal(momentDeLaJournee(new Date("2026-12-10T08:30:00Z")), "ce soir"); // 19:30
  assert.equal(momentDeLaJournee(new Date("2026-12-10T12:00:00Z")), "cette nuit"); // 23:00
  assert.equal(momentDeLaJournee(new Date("2026-12-09T17:30:00Z")), "cette nuit"); // 04:30
});

test("titre du point de situation", () => {
  assert.equal(titreSituation({ genre: "commune", nom: "Païta" }, MAINTENANT), "Situation ce matin à Païta");
  assert.equal(titreSituation({ genre: "province", nom: "Province Sud" }, MAINTENANT), "Situation ce matin dans la Province Sud");
  assert.equal(titreSituation(null, MAINTENANT), "Situation ce matin en Nouvelle-Calédonie");
});

test("résumé : dit ce qui est signalé et ce qui est vérifié", () => {
  const r = resumeSituation({ comptes: compterParCategorie(POINTS), verifies: 2, genre: "commune" });
  assert.equal(
    r,
    "Dans la commune, en ce moment : 3 dangers, 1 info météo et 2 perturbations. 2 points sont vérifiés par une source officielle ; les autres viennent des habitants et ne sont pas encore vérifiés.",
  );
});

test("résumé vide : « Rien de signalé », jamais route libre ni calme", () => {
  const vide = { danger: 0, perturbation: 0, meteo: 0 };
  assert.equal(resumeSituation({ comptes: vide, verifies: 0, genre: "commune" }), "Rien de signalé dans la commune en ce moment.");
  assert.equal(resumeSituation({ comptes: vide, verifies: 0, genre: null }), "Rien de signalé en Calédonie en ce moment.");
});

test("résumé : aucune phrase interdite, quels que soient les nombres", () => {
  for (const genre of ["commune", "province", null] as const) {
    for (const d of [0, 1, 3]) {
      for (const m of [0, 1, 2]) {
        for (const p of [0, 1, 4]) {
          for (const v of [0, 1, 2, 9]) {
            const r = resumeSituation({ comptes: { danger: d, meteo: m, perturbation: p }, verifies: v, genre });
            assert.doesNotMatch(r, INTERDITS, r);
            assert.ok(r.length > 10);
          }
        }
      }
    }
  }
  assert.equal(
    resumeSituation({ comptes: { danger: 1, meteo: 0, perturbation: 0 }, verifies: 1, genre: "commune" }),
    "Dans la commune, en ce moment : 1 danger. Il est vérifié par une source officielle.",
  );
});

test("numérotation dans l'ordre de la liste", () => {
  assert.deepEqual(numeroter([{ id: "a" }, { id: "b" }]), { a: 1, b: 2 });
});

test("journal du jour : seulement aujourd'hui (Nouméa), dans l'ordre, sans nom de membre", () => {
  const j = journalDuJour(
    [
      { type: "route_coupee", lieu: "RM4, radier", publie_le: ilYa(63) },
      { type: "travaux", lieu: null, publie_le: ilYa(24 * 60) }, // hier
    ],
    [{ niveau: "vigilance", created_at: ilYa(107), retiree_at: null }],
    MAINTENANT,
  );
  assert.deepEqual(
    j.map((e) => `${e.heure} ${e.texte}`),
    [
      "06:58 Annonce « Vigilance » publiée pour les habitants",
      "07:42 Route coupée · RM4, radier : publié « Vérifié » sur la carte",
    ],
  );
  // Minuit de Nouméa = 13:00 UTC la veille : 8 h 50 plus tôt, c'est hier.
  assert.equal(journalDuJour([{ type: "travaux", lieu: null, publie_le: ilYa(8 * 60 + 50) }], [], MAINTENANT).length, 0);
});
