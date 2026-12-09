// Vigie NC Organisations, étape 3a : publier sur la carte publique (lib/org.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  ajouterJours,
  CHANTIER_JOURS_MAX,
  codeErreurOrg,
  DUREES_PUBLICATION,
  jourNoumea,
  manquePublication,
  messageErreurOrg,
  peutPublier,
  PUB_DESCRIPTION_MAX,
  PUB_LIEU_MAX,
  typeAlerte,
  type BrouillonPublication,
} from "../lib/org";

const PRET: BrouillonPublication = {
  type: "travaux",
  position: { lat: -22.16, lng: 166.5 },
  dansTerritoire: true,
  lieu: "RT1, pont de la Dumbéa",
  description: "",
  fin: null,
};

test("peutPublier : rôle, statut et territoire", () => {
  assert.equal(peutPublier("owner", "actif", true), true);
  assert.equal(peutPublier("admin", "actif", true), true);
  assert.equal(peutPublier("operator", "actif", true), true);
  assert.equal(peutPublier("viewer", "actif", true), false);
  assert.equal(peutPublier("owner", "suspendu", true), false);
  assert.equal(peutPublier("owner", "actif", false), false);
});

test("typeAlerte : seuls les dangers préviennent les habitants", () => {
  for (const t of ["accident", "route_coupee", "inondation", "feu", "danger", "meteo"]) assert.equal(typeAlerte(t), true, t);
  for (const t of ["travaux", "bouchon", "autre", "sos", null]) assert.equal(typeAlerte(t), false, String(t));
});

test("durées proposées dans les limites de la base (1 à 168 h)", () => {
  for (const d of DUREES_PUBLICATION) assert.ok(d.heures >= 1 && d.heures <= 168, d.label);
  assert.ok(DUREES_PUBLICATION.some((d) => d.heures === 24));
});

test("jourNoumea : date de Nouméa (UTC+11)", () => {
  assert.equal(jourNoumea(new Date("2026-12-08T12:59:00Z")), "2026-12-08");
  assert.equal(jourNoumea(new Date("2026-12-08T13:00:00Z")), "2026-12-09");
});

test("ajouterJours : fins de mois et d'année", () => {
  assert.equal(ajouterJours("2026-12-30", 3), "2027-01-02");
  assert.equal(ajouterJours("2028-02-28", 1), "2028-02-29");
  assert.equal(ajouterJours("2026-12-08", 0), "2026-12-08");
});

test("manquePublication : brouillon prêt", () => {
  assert.equal(manquePublication(PRET, "2026-12-08"), null);
});

test("manquePublication : chaque manque, dans l'ordre", () => {
  const j = "2026-12-08";
  assert.match(manquePublication({ ...PRET, type: null }, j) ?? "", /type/);
  assert.match(manquePublication({ ...PRET, type: "sos" }, j) ?? "", /SOS/);
  assert.match(manquePublication({ ...PRET, position: null }, j) ?? "", /carte/);
  assert.equal(manquePublication({ ...PRET, dansTerritoire: false }, j), messageErreurOrg(new Error("hors_territoire"), "x"));
  assert.equal(manquePublication({ ...PRET, lieu: " a " }, j), messageErreurOrg(new Error("lieu_manquant"), "x"));
  assert.match(manquePublication({ ...PRET, lieu: "x".repeat(PUB_LIEU_MAX + 1) }, j) ?? "", /80/);
  assert.equal(manquePublication({ ...PRET, lieu: "x".repeat(PUB_LIEU_MAX) }, j), null);
  assert.notEqual(manquePublication({ ...PRET, description: "x".repeat(PUB_DESCRIPTION_MAX + 1) }, j), null);
  assert.equal(manquePublication({ ...PRET, description: "x".repeat(PUB_DESCRIPTION_MAX) }, j), null);
});

test("manquePublication : date de fin de chantier", () => {
  const j = "2026-12-08";
  assert.equal(manquePublication({ ...PRET, fin: j }, j), null);
  assert.equal(manquePublication({ ...PRET, fin: ajouterJours(j, CHANTIER_JOURS_MAX) }, j), null);
  assert.notEqual(manquePublication({ ...PRET, fin: ajouterJours(j, CHANTIER_JOURS_MAX + 1) }, j), null);
  assert.notEqual(manquePublication({ ...PRET, fin: "2026-12-07" }, j), null);
  assert.equal(
    manquePublication({ ...PRET, type: "danger", fin: j }, j),
    messageErreurOrg(new Error("chantier_type_invalide"), "x"),
  );
});

test("codes d'erreur de la publication reconnus et traduits", () => {
  for (const code of [
    "territoire_requis",
    "hors_territoire",
    "trop_de_publications",
    "lieu_manquant",
    "description_trop_longue",
    "chantier_date_invalide",
    "chantier_type_invalide",
    "duree_invalide",
    "publication_introuvable",
    "position_hors_nc",
  ]) {
    assert.equal(codeErreurOrg({ message: code }), code, code);
    assert.notEqual(messageErreurOrg({ message: code }, "REPLI"), "REPLI", code);
  }
});

// Annonces de l'espace (migration 13).
import { ANNONCE_DUREES, manqueAnnonce } from "../lib/org";

test("annonces : durées proposées dans les limites de la base (1 à 72 h)", () => {
  for (const d of ANNONCE_DUREES) assert.ok(d.heures >= 1 && d.heures <= 72, d.label);
});

test("manqueAnnonce : niveau, longueur, notification", () => {
  const ok = { niveau: "vigilance" as const, texte: "Route coupée au col de la Pirogue", notifier: true };
  assert.equal(manqueAnnonce(ok), null);
  assert.notEqual(manqueAnnonce({ ...ok, niveau: null }), null);
  assert.notEqual(manqueAnnonce({ ...ok, texte: "  court   " }), null);
  assert.notEqual(manqueAnnonce({ ...ok, texte: "x".repeat(281) }), null);
  assert.equal(manqueAnnonce({ ...ok, texte: "x".repeat(280) }), null);
  assert.equal(
    manqueAnnonce({ ...ok, niveau: "info" }),
    messageErreurOrg(new Error("annonce_notif_info"), "x"),
  );
  assert.equal(manqueAnnonce({ ...ok, niveau: "info", notifier: false }), null);
});

test("codes d'erreur des annonces reconnus et traduits", () => {
  for (const code of [
    "annonce_niveau_invalide",
    "annonce_trop_courte",
    "annonce_trop_longue",
    "annonce_duree_invalide",
    "annonce_notif_info",
    "trop_d_annonces",
    "trop_de_notifications",
    "annonce_introuvable",
  ]) {
    assert.equal(codeErreurOrg({ message: code }), code, code);
    assert.notEqual(messageErreurOrg({ message: code }, "REPLI"), "REPLI", code);
  }
});
