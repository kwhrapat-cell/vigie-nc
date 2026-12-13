// Vigie NC Organisations : indices de lieu lus par l'IA (lib/lieu-photo.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { lireIndices, nettoyerIndice, phraseIndices, requetesIndices } from "../lib/lieu-photo";

test("indice : textes refusés (lien, téléphone, e-mail, vide, trop long)", () => {
  assert.equal(nettoyerIndice("  Rue   Jules Ferry "), "Rue Jules Ferry");
  assert.equal(nettoyerIndice("RT1"), "RT1");
  assert.equal(nettoyerIndice("www.boutique.nc"), null);
  assert.equal(nettoyerIndice("Appeler 27 12 34 56"), null);
  assert.equal(nettoyerIndice("contact@mairie.nc"), null);
  assert.equal(nettoyerIndice("ab"), null);
  assert.equal(nettoyerIndice("12345"), null);
  assert.equal(nettoyerIndice("x".repeat(81)), null);
  assert.equal(nettoyerIndice(42), null);
});

test("lecture de la réponse : 4 au plus, sans doublon, genre inconnu = lieu", () => {
  const r = lireIndices({
    indices: [
      { texte: "Pharmacie du Pont", genre: "enseigne" },
      { texte: "Rue Jules Ferry", genre: "rue" },
      { texte: "rue jules ferry", genre: "rue" },
      { texte: "École de Boulari", genre: "inconnu" },
      { texte: "http://x.nc", genre: "lieu" },
      { texte: "RT1", genre: "route" },
      { texte: "Magasin", genre: "enseigne" },
      null,
    ],
  });
  assert.deepEqual(r.map((i) => i.texte), ["Pharmacie du Pont", "Rue Jules Ferry", "École de Boulari", "RT1"]);
  assert.equal(r[2].genre, "lieu");
  assert.deepEqual(lireIndices(null), []);
  assert.deepEqual(lireIndices({ indices: "non" }), []);
});

test("recherches : rues et routes d'abord, 3 au plus", () => {
  const r = lireIndices({
    indices: [
      { texte: "Pharmacie du Pont", genre: "enseigne" },
      { texte: "École de Boulari", genre: "batiment" },
      { texte: "RT1", genre: "route" },
      { texte: "Rue Jules Ferry", genre: "rue" },
    ],
  });
  assert.deepEqual(requetesIndices(r), ["Rue Jules Ferry", "RT1", "École de Boulari"]);
});

test("phrase pour l'agent", () => {
  assert.equal(phraseIndices([]), "L'IA n'a lu aucun nom de rue ni d'enseigne sur cette photo.");
  assert.equal(
    phraseIndices([{ texte: "RT1", genre: "route" }, { texte: "Pharmacie du Pont", genre: "enseigne" }]),
    "L'IA a lu : « RT1 », « Pharmacie du Pont ».",
  );
});
