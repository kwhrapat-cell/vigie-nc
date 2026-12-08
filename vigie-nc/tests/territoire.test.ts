// Vigie NC Organisations (étape 2d) : territoire d'une commune ou province (lib/territoire.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  codeTerritoireValide,
  dansTerritoire,
  emprise,
  genreTerritoire,
  libelleTerritoire,
  lireGeo,
  MARGE_M,
  territoireARappeler,
  type MultiPolygone,
} from "../lib/territoire";

// Un carré d'environ 11 km de côté vers Païta, troué au centre (1 km),
// et une petite île au large.
const CARRE: MultiPolygone = [
  [
    [[166.30, -22.20], [166.40, -22.20], [166.40, -22.10], [166.30, -22.10], [166.30, -22.20]],
    [[166.345, -22.155], [166.355, -22.155], [166.355, -22.145], [166.345, -22.145], [166.345, -22.155]],
  ],
  [[[166.60, -22.40], [166.61, -22.40], [166.61, -22.39], [166.60, -22.39], [166.60, -22.40]]],
];

test("territoire : un point à l'intérieur compte, un point loin dehors non", () => {
  assert.equal(dansTerritoire(-22.12, 166.32, CARRE), true);
  assert.equal(dansTerritoire(-22.395, 166.605, CARRE), true, "île au large");
  assert.equal(dansTerritoire(-22.30, 166.50, CARRE), false);
  assert.equal(dansTerritoire(-21.0, 165.0, CARRE), false);
});

test("territoire : la marge rattrape les routes de bord de mer", () => {
  // ≈ 100 m à l'est du bord : dedans avec la marge, dehors sans.
  const lng = 166.40 + 100 / (111_320 * Math.cos((22.15 * Math.PI) / 180));
  assert.equal(dansTerritoire(-22.15, lng, CARRE), true);
  assert.equal(dansTerritoire(-22.15, lng, CARRE, 0), false);
  // ≈ 1 km dehors : jamais.
  assert.equal(dansTerritoire(-22.15, 166.41, CARRE), false);
  assert.ok(MARGE_M >= 100 && MARGE_M <= 500);
});

test("territoire : un trou du polygone compte comme dehors, sauf près de son bord", () => {
  assert.equal(dansTerritoire(-22.15, 166.35, CARRE), false);
  assert.equal(dansTerritoire(-22.15, 166.3455, CARRE), true);
});

test("territoire : valeurs incorrectes refusées sans planter", () => {
  assert.equal(dansTerritoire(Number.NaN, 166.32, CARRE), false);
  assert.equal(dansTerritoire(-22.12, 166.32, []), false);
  assert.equal(lireGeo(null), null);
  assert.equal(lireGeo("pas du json"), null);
  assert.equal(lireGeo({ type: "Point", coordinates: [166, -22] }), null);
  assert.equal(lireGeo({ type: "MultiPolygon", coordinates: [[[[166, -22], [167, -22]]]] }), null, "anneau trop court");
  assert.equal(lireGeo({ type: "MultiPolygon", coordinates: [[[["a", -22], [167, -22], [167, -21], ["a", -22]]]] }), null);
});

test("territoire : lecture du GeoJSON renvoyé par la base", () => {
  const geo = { type: "MultiPolygon", coordinates: CARRE };
  assert.deepEqual(lireGeo(geo), CARRE);
  assert.deepEqual(lireGeo(JSON.stringify(geo)), CARRE);
  const poly = lireGeo({ type: "Polygon", coordinates: CARRE[0] });
  assert.deepEqual(poly, [CARRE[0]]);
});

test("territoire : emprise pour cadrer la carte", () => {
  assert.deepEqual(emprise(CARRE), [[-22.40, 166.30], [-22.10, 166.61]]);
});

test("territoire : codes et libellés", () => {
  assert.equal(genreTerritoire("commune"), "commune");
  assert.equal(genreTerritoire("province"), "province");
  assert.equal(genreTerritoire("btp"), null);
  assert.equal(codeTerritoireValide("commune", "98821"), true);
  assert.equal(codeTerritoireValide("commune", "98801"), true);
  assert.equal(codeTerritoireValide("commune", "98833"), true);
  assert.equal(codeTerritoireValide("commune", "98800"), false);
  assert.equal(codeTerritoireValide("commune", "98834"), false);
  assert.equal(codeTerritoireValide("commune", "sud"), false);
  assert.equal(codeTerritoireValide("province", "sud"), true);
  assert.equal(codeTerritoireValide("province", "iles"), true);
  assert.equal(codeTerritoireValide("province", "est"), false);
  assert.equal(libelleTerritoire({ genre: "commune", nom: "Païta" }), "Commune de Païta");
  assert.equal(libelleTerritoire({ genre: "province", nom: "Province Sud" }), "Province Sud");
});

test("territoire : pas de répétition sous le nom de l'espace", () => {
  assert.equal(territoireARappeler("Commune de Païta", { nom: "Païta" }), false);
  assert.equal(territoireARappeler("Ville de PAITA", { nom: "Païta" }), false);
  assert.equal(territoireARappeler("Ville du Mont-Dore", { nom: "Le Mont-Dore" }), false);
  assert.equal(territoireARappeler("Mairie de l'Île-des-Pins", { nom: "L'Île-des-Pins" }), false);
  assert.equal(territoireARappeler("Province Sud", { nom: "Province Sud" }), false);
  assert.equal(territoireARappeler("Services techniques", { nom: "Païta" }), true);
  assert.equal(territoireARappeler("Ville de Koumac", { nom: "Koné" }), true);
});
