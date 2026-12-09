// Annonces d'une commune : le téléphone ne montre que celles de son périmètre.
import { test } from "node:test";
import assert from "node:assert/strict";
import { annoncesPourMoi, dansPerimetre, destinataires, libelleZone, textePerimetre } from "../lib/annonces-zone";
import { offsetKm } from "../lib/geo";
import type { Annonce, Perimetre } from "../lib/types";

const BOULARI = { lat: -22.2312, lng: 166.5262 };
const MONT_DORE: Perimetre = { id: "mont-dore", nom: "Ville du Mont-Dore", ...BOULARI, rayonM: 12_000 };

function annonce(id: string, zone: Perimetre | null | undefined): Annonce {
  return {
    id,
    niveau: "vigilance",
    texte: "Radier de La Coulée fermé.",
    source: null,
    createdAt: "2026-11-10T08:00:00Z",
    expiresAt: "2026-11-10T12:00:00Z",
    ...(zone === undefined ? {} : { zone }),
  };
}

const NC = annonce("nc", null);
const ANCIENNE_COPIE = annonce("ancienne", undefined);
const COMMUNE = annonce("commune", MONT_DORE);

test("annonces de commune : dans le périmètre, on les voit", () => {
  const dedans = offsetKm(BOULARI, 0, 11);
  assert.ok(dansPerimetre(MONT_DORE, dedans));
  assert.deepEqual(annoncesPourMoi([NC, COMMUNE], dedans).map((a) => a.id), ["nc", "commune"]);
});

test("annonces de commune : dehors ou sans position, seulement toute la Calédonie", () => {
  const dehors = offsetKm(BOULARI, 0, 13);
  assert.equal(dansPerimetre(MONT_DORE, dehors), false);
  assert.deepEqual(annoncesPourMoi([NC, COMMUNE], dehors).map((a) => a.id), ["nc"]);
  assert.deepEqual(annoncesPourMoi([NC, COMMUNE], null).map((a) => a.id), ["nc"]);
});

test("annonces de commune : une ancienne copie sans zone vaut toute la Calédonie", () => {
  assert.deepEqual(annoncesPourMoi([ANCIENNE_COPIE], null).map((a) => a.id), ["ancienne"]);
  assert.equal(libelleZone(ANCIENNE_COPIE), "Toute la NC");
});

test("annonces de commune : celle ouverte depuis une notification reste visible", () => {
  assert.deepEqual(annoncesPourMoi([COMMUNE], null, "commune").map((a) => a.id), ["commune"]);
  assert.deepEqual(annoncesPourMoi([COMMUNE], null, "autre").map((a) => a.id), []);
});

test("annonces de commune : textes", () => {
  assert.equal(libelleZone(NC), "Toute la NC");
  assert.equal(libelleZone(COMMUNE), "Ville du Mont-Dore");
  assert.equal(destinataires(NC), "pour toute la Calédonie");
  assert.equal(destinataires(COMMUNE), "pour Ville du Mont-Dore");
  assert.equal(textePerimetre(MONT_DORE), "12 km autour du centre");
  assert.equal(textePerimetre({ ...MONT_DORE, rayonM: 7_500 }), "7,5 km autour du centre");
});

// ---------------------------------------------------------------------
// Annonces d'un espace Organisations (commune ou province) : seulement
// DANS le territoire, vérifié avec le contour (décision « 1a », 09/12/2026).
// ---------------------------------------------------------------------
import { contoursUtiles, dansTerritoireAnnonce, type ContourCommune } from "../lib/annonces-zone";
import { lireContours } from "../lib/contours-communes";

// Deux communes carrées voisines (≈ 11 km de côté), une troisième ailleurs.
const carre = (lng: number, lat: number, d = 0.1) => [[[[lng, lat], [lng + d, lat], [lng + d, lat + d], [lng, lat + d], [lng, lat]]]];
const CONTOURS: ContourCommune[] = [
  { code: "98821", province: "sud", geo: carre(166.3, -22.2) },
  { code: "98818", province: "sud", geo: carre(166.4, -22.2) },
  { code: "98811", province: "nord", geo: carre(164.8, -21.1) },
];
// Cercle de « Païta » : contient tout son carré… et une partie du voisin.
const PAITA: Perimetre = {
  id: "98821", nom: "Commune de Païta", lat: -22.15, lng: 166.35, rayonM: 9_000,
  territoire: { genre: "commune", code: "98821" },
};
const SUD: Perimetre = {
  id: "sud", nom: "Province Sud", lat: -22.15, lng: 166.4, rayonM: 20_000,
  territoire: { genre: "province", code: "sud" },
};
const ANN_PAITA = annonce("paita", PAITA);
const DANS_PAITA = { lat: -22.15, lng: 166.35 };
const CHEZ_LE_VOISIN = { lat: -22.15, lng: 166.42 }; // dans le cercle, hors de Païta

test("annonce de territoire : vue dans la commune", () => {
  assert.deepEqual(annoncesPourMoi([NC, ANN_PAITA], DANS_PAITA, null, CONTOURS).map((a) => a.id), ["nc", "paita"]);
});

test("annonce de territoire : pas chez le voisin, même dans le cercle", () => {
  assert.ok(dansPerimetre(PAITA, CHEZ_LE_VOISIN));
  assert.deepEqual(annoncesPourMoi([NC, ANN_PAITA], CHEZ_LE_VOISIN, null, CONTOURS).map((a) => a.id), ["nc"]);
});

test("annonce de territoire : contours pas encore chargés = pas montrée", () => {
  assert.deepEqual(annoncesPourMoi([ANN_PAITA], DANS_PAITA, null, null).map((a) => a.id), []);
  assert.deepEqual(annoncesPourMoi([ANN_PAITA], DANS_PAITA).map((a) => a.id), []);
});

test("annonce de territoire : ouverte depuis une notification, elle reste", () => {
  assert.deepEqual(annoncesPourMoi([ANN_PAITA], null, "paita", null).map((a) => a.id), ["paita"]);
});

test("annonce de province : toutes ses communes, pas les autres provinces", () => {
  assert.ok(dansTerritoireAnnonce(SUD.territoire!, CHEZ_LE_VOISIN, CONTOURS));
  assert.ok(dansTerritoireAnnonce(SUD.territoire!, DANS_PAITA, CONTOURS));
  assert.equal(dansTerritoireAnnonce(SUD.territoire!, { lat: -21.05, lng: 164.85 }, CONTOURS), false);
});

test("annonce de territoire : marge de 300 m au bord (routes de bord de mer)", () => {
  const auBord = { lat: -22.15, lng: 166.3 - 0.002 }; // ≈ 200 m dehors
  const loin = { lat: -22.15, lng: 166.3 - 0.01 }; // ≈ 1 km dehors
  assert.ok(dansTerritoireAnnonce(PAITA.territoire!, auBord, CONTOURS));
  assert.equal(dansTerritoireAnnonce(PAITA.territoire!, loin, CONTOURS), false);
});

test("contours chargés seulement si une annonce de territoire peut concerner", () => {
  assert.equal(contoursUtiles([NC, COMMUNE], DANS_PAITA), false);
  assert.equal(contoursUtiles([ANN_PAITA], null), false);
  assert.equal(contoursUtiles([ANN_PAITA], { lat: -21, lng: 165 }), false);
  assert.equal(contoursUtiles([ANN_PAITA], DANS_PAITA), true);
});

test("fichier des contours : lecture prudente", () => {
  assert.equal(lireContours(null), null);
  assert.equal(lireContours({ communes: [] }), null);
  assert.equal(lireContours({ communes: [{ code: 1 }] }), null);
  assert.equal(lireContours({ communes: CONTOURS })?.length, 3);
});

test("fichier des contours publié : 33 communes, chaque mairie dans sa commune", async () => {
  const { readFileSync } = await import("node:fs");
  const c = lireContours(JSON.parse(readFileSync(new URL("../public/limites/communes-nc-v1.json", import.meta.url), "utf8")));
  assert.equal(c?.length, 33);
  // Centre de Païta, de Nouméa (place des Cocotiers), de Koné.
  const ici = (code: string, lat: number, lng: number) =>
    c!.filter((x) => dansTerritoireAnnonce({ genre: "commune", code: x.code }, { lat, lng }, [x])).map((x) => x.code);
  assert.deepEqual(ici("98821", -22.1335, 166.358), ["98821"]);
  assert.deepEqual(ici("98818", -22.2758, 166.4485), ["98818"]);
  assert.deepEqual(ici("98811", -21.0595, 164.8658), ["98811"]);
});
