// Vigie NC Pro : publier un point officiel (logique de l'écran /pro).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  dureeParDefaut,
  dureesPour,
  dureeValide,
  heuresDe,
  libelleJusqua,
  manque,
  messagePublie,
  nomCommune,
  peutPrevenir,
  requetesLieu,
  sourcePublique,
  type Brouillon,
} from "../lib/pro";
import type { Perimetre } from "../lib/types";

const PAITA: Perimetre = { id: "paita", nom: "Ville de Païta", lat: -22.13, lng: 166.36, rayonM: 25_000 };
const MONT_DORE: Perimetre = { id: "mont-dore", nom: "Ville du Mont-Dore", lat: -22.23, lng: 166.53, rayonM: 12_000 };
// 8 décembre 2026, 10 h à Nouméa
const MAINTENANT = new Date("2026-12-07T23:00:00Z");

function brouillon(b: Partial<Brouillon> = {}): Brouillon {
  return {
    type: "route_coupee",
    position: { lat: -22.13, lng: 166.36 },
    dansCommune: true,
    lieu: "Radier de la Tamoa",
    description: "",
    duree: "24h",
    fin: "",
    source: "Ville de Païta",
    ...b,
  };
}

test("pro : la date de fin est réservée aux travaux", () => {
  assert.ok(dureesPour("travaux").some((d) => d.id === "fin"));
  assert.ok(!dureesPour("route_coupee").some((d) => d.id === "fin"));
  assert.equal(dureeValide("route_coupee", "fin"), "24h");
  assert.equal(dureeValide("travaux", "fin"), "fin");
  assert.equal(heuresDe("travaux", "fin"), null);
  assert.equal(heuresDe("route_coupee", "fin"), 24);
  assert.equal(heuresDe("inondation", "7j"), 168);
});

test("pro : durée d'office selon le type", () => {
  assert.equal(dureeParDefaut("travaux"), "7j");
  assert.equal(dureeParDefaut("chaussee_degradee"), "3j");
  assert.equal(dureeParDefaut("accident"), "6h");
  assert.equal(dureeParDefaut("route_coupee"), "24h");
  assert.equal(dureeParDefaut(null), "24h");
});

test("pro : seuls les dangers peuvent prévenir les abonnés", () => {
  assert.ok(peutPrevenir("route_coupee"));
  assert.ok(peutPrevenir("inondation"));
  assert.ok(peutPrevenir("meteo"));
  assert.equal(peutPrevenir("travaux"), false);
  assert.equal(peutPrevenir("chaussee_degradee"), false);
  assert.equal(peutPrevenir(null), false);
});

test("pro : la source d'un agent est le nom de sa commune, jamais sa saisie", () => {
  assert.equal(sourcePublique(PAITA, "Autre chose"), "Ville de Païta");
  assert.equal(sourcePublique(null, "  Réseau routier  "), "Réseau routier");
  assert.equal(sourcePublique(null, " "), null);
  assert.equal(sourcePublique(null, "x".repeat(80))?.length, 60);
});

test("pro : nom de la commune tiré du périmètre", () => {
  assert.equal(nomCommune(PAITA), "Païta");
  assert.equal(nomCommune(MONT_DORE), "Mont-Dore");
  assert.equal(nomCommune({ ...PAITA, nom: "Commune de l'Île des Pins" }), "Île des Pins");
  assert.equal(nomCommune({ ...PAITA, nom: "Yaté" }), "Yaté");
  assert.equal(nomCommune(null), null);
});

test("pro : recherches du lieu, avec la commune d'abord et sans doublon", () => {
  assert.deepEqual(requetesLieu("Radier de la Tamoa", PAITA), ["Radier de la Tamoa, Païta", "Radier de la Tamoa"]);
  assert.deepEqual(requetesLieu("Tontouta, Païta", PAITA), ["Tontouta, Païta"]);
  assert.deepEqual(requetesLieu("RT1 Savannah", null), ["RT1 Savannah"]);
  assert.deepEqual(requetesLieu("  ", PAITA, ["Tamoa"]), ["Tamoa, Païta", "Tamoa"]);
  assert.ok(requetesLieu("A1", PAITA, ["B1", "C1", "D1"]).length <= 4);
});

test("pro : ce qui manque avant de publier", () => {
  assert.equal(manque(brouillon(), MAINTENANT), null);
  assert.match(manque(brouillon({ type: null }), MAINTENANT) ?? "", /ce qui se passe/);
  assert.match(manque(brouillon({ position: null }), MAINTENANT) ?? "", /carte/);
  assert.match(manque(brouillon({ dansCommune: false }), MAINTENANT) ?? "", /en dehors/);
  assert.match(manque(brouillon({ lieu: " " }), MAINTENANT) ?? "", /lieu/);
  assert.match(manque(brouillon({ description: "x".repeat(201) }), MAINTENANT) ?? "", /200/);
  assert.match(manque(brouillon({ source: null }), MAINTENANT) ?? "", /source/);
});

test("pro : date de fin des travaux entre aujourd'hui et 6 mois", () => {
  const travaux = { type: "travaux" as const, duree: "fin" as const };
  assert.match(manque(brouillon({ ...travaux, fin: "" }), MAINTENANT) ?? "", /date de fin/);
  assert.match(manque(brouillon({ ...travaux, fin: "2026-12-07" }), MAINTENANT) ?? "", /6 mois/);
  assert.equal(manque(brouillon({ ...travaux, fin: "2026-12-08" }), MAINTENANT), null);
  assert.equal(manque(brouillon({ ...travaux, fin: "2027-01-31" }), MAINTENANT), null);
  assert.match(manque(brouillon({ ...travaux, fin: "2027-12-31" }), MAINTENANT) ?? "", /6 mois/);
});

test("pro : jusqu'à quand, en heure de Nouméa", () => {
  // 14 h 05 à Nouméa le même jour
  assert.equal(
    libelleJusqua({ expiresAt: "2026-12-08T03:05:00Z", finAnnoncee: null, actif: true }, MAINTENANT),
    "jusqu'à 14:05",
  );
  assert.match(
    libelleJusqua({ expiresAt: "2026-12-10T03:05:00Z", finAnnoncee: null, actif: true }, MAINTENANT),
    /^jusqu'au 10 déc\. à 14:05$/,
  );
  assert.match(libelleJusqua({ expiresAt: "2026-12-21T13:00:00Z", finAnnoncee: "2026-12-20", actif: true }, MAINTENANT), /20 déc/);
  assert.equal(libelleJusqua({ expiresAt: "2026-12-08T03:05:00Z", finAnnoncee: null, actif: false }, MAINTENANT), "terminé");
});

test("pro : message après publication, jamais « confirmé »", () => {
  const cree = messagePublie("cree", "Ville de Païta");
  const existant = messagePublie("verifie_existant", "Ville de Païta");
  assert.match(cree, /Vérifié · Ville de Païta/);
  assert.match(existant, /déjà signalé/);
  for (const t of [cree, existant]) assert.doesNotMatch(t, /confirm|libre|dégagée/i);
});
