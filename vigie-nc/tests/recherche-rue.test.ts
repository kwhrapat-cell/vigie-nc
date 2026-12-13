// Vigie NC Organisations : trouver une rue tapée par un agent (lib/recherche-rue.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { libelleLieu, lireResultatsRue, texteRecherche, urlRechercheRue } from "../lib/recherche-rue";
import type { MultiPolygone } from "../lib/territoire";

// Un carré d'environ 11 km de côté vers Païta.
const CARRE: MultiPolygone = [
  [[[166.30, -22.20], [166.40, -22.20], [166.40, -22.10], [166.30, -22.10], [166.30, -22.20]]],
];
const PAITA = { nom: "Païta", genre: "commune" as const, geo: CARRE };

test("texte trop court ou vide : aucune recherche", () => {
  assert.equal(urlRechercheRue("  ", PAITA), null);
  assert.equal(urlRechercheRue("ab", null), null);
  assert.equal(texteRecherche("  rue   Jules  Ferry "), "rue Jules Ferry");
  assert.equal(texteRecherche("x".repeat(500)).length, 120);
});

test("la commune est ajoutée et la recherche reste dans son rectangle", () => {
  const url = urlRechercheRue("rue de la Mairie", PAITA)!;
  const u = new URL(url);
  assert.equal(u.hostname, "nominatim.openstreetmap.org");
  assert.equal(u.searchParams.get("q"), "rue de la Mairie, Païta");
  assert.equal(u.searchParams.get("bounded"), "1");
  assert.equal(u.searchParams.get("countrycodes"), "nc");
  assert.equal(u.searchParams.get("viewbox"), "166.2900,-22.0900,166.4100,-22.2100");
});

test("commune déjà tapée : pas ajoutée deux fois ; province : jamais ajoutée", () => {
  assert.equal(new URL(urlRechercheRue("rue X, PAÏTA", PAITA)!).searchParams.get("q"), "rue X, PAÏTA");
  const sud = { nom: "Province Sud", genre: "province" as const, geo: CARRE };
  assert.equal(new URL(urlRechercheRue("RT1 Tontouta", sud)!).searchParams.get("q"), "RT1 Tontouta");
});

test("sans territoire : toute la Calédonie", () => {
  const u = new URL(urlRechercheRue("rue Jules Ferry", null)!);
  assert.equal(u.searchParams.get("q"), "rue Jules Ferry");
  assert.equal(u.searchParams.get("viewbox"), "163.5,-19.5,168.2,-22.8");
});

test("résultats : hors territoire retirés, doublons fusionnés, précision lisible", () => {
  const reponse = [
    { lat: "-22.15", lon: "166.35", name: "Rue de la Mairie", address: { suburb: "Centre", town: "Païta" } },
    // même rue, autre morceau à 50 m : un seul résultat
    { lat: "-22.1504", lon: "166.3503", name: "Rue de la Mairie", address: { town: "Païta" } },
    // même nom à Nouméa : hors du territoire
    { lat: "-22.27", lon: "166.44", name: "Rue de la Mairie", address: { city: "Nouméa" } },
    { lat: "-22.12", lon: "166.31", name: "", address: { road: "Route de Tontouta", village: "Tontouta" } },
    { lat: "abc", lon: "166.3", name: "Cassé" },
    { lat: "48.8", lon: "2.3", name: "Paris" },
    null,
  ];
  const r = lireResultatsRue(reponse, CARRE);
  assert.equal(r.length, 2);
  assert.deepEqual(r[0], { lat: -22.15, lng: 166.35, nom: "Rue de la Mairie", precision: "Centre, Païta" });
  assert.equal(r[1].nom, "Route de Tontouta");
  assert.equal(r[1].precision, "Tontouta");
  assert.equal(libelleLieu(r[0]), "Rue de la Mairie, Centre, Païta");
  assert.equal(libelleLieu({ ...r[0], precision: "" }), "Rue de la Mairie");
});

test("résultats : 5 au plus, réponse invalide = liste vide", () => {
  const beaucoup = Array.from({ length: 10 }, (_, i) => ({ lat: String(-22.11 - i * 0.008), lon: "166.35", name: `Rue ${i}` }));
  assert.equal(lireResultatsRue(beaucoup, CARRE).length, 5);
  assert.deepEqual(lireResultatsRue({ erreur: 1 }, CARRE), []);
  assert.equal(lireResultatsRue(beaucoup, null).length, 5);
});
