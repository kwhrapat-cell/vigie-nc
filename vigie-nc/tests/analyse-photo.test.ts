// Photo d'abord (07/12/2026) : lecture de la réponse de l'IA (type proposé
// seulement si elle est assez sûre, description filtrée, zones à flouter
// gardées dans l'image), image reçue par le serveur, appel de l'API.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  agrandirZone,
  imageValide,
  interpreterAnalyse,
  lireReponseAnalyse,
  nettoyerDescription,
  nettoyerZone,
  PHRASE_PROPOSITION,
} from "../lib/analyse-photo";
import { analyserPhotoIa } from "../lib/ia";
import { SIGNALABLE_TYPES } from "../lib/types";

const zone = { x: 0.25, y: 0.25, largeur: 0.25, hauteur: 0.5 };

test("analyse : type proposé seulement si l'IA est assez sûre et la photo montre la route", () => {
  const base = { evenement: true, type: "inondation", confiance: "haute", description: "Eau sur la route.", zones: [] };
  assert.equal(interpreterAnalyse(base).type, "inondation");
  assert.equal(interpreterAnalyse({ ...base, confiance: "moyenne" }).type, "inondation");
  assert.equal(interpreterAnalyse({ ...base, confiance: "faible" }).type, null);
  assert.equal(interpreterAnalyse({ ...base, evenement: false }).type, null);
  assert.equal(interpreterAnalyse({ ...base, type: "sos" }).type, null, "jamais de SOS proposé");
  assert.equal(interpreterAnalyse({ ...base, type: "vol" }).type, null);
  assert.equal(interpreterAnalyse(null).type, null);
  // Sans type, pas de description non plus.
  assert.equal(interpreterAnalyse({ ...base, confiance: "faible" }).description, null);
});

test("analyse : les zones à flouter sont gardées même si la photo est hors sujet", () => {
  const r = interpreterAnalyse({ evenement: false, type: "autre", confiance: "haute", description: "", zones: [zone] });
  assert.equal(r.type, null);
  assert.equal(r.zones.length, 1);
});

test("zones : bornées à l'image, invalides et minuscules écartées, 12 au plus", () => {
  assert.deepEqual(nettoyerZone({ x: -0.5, y: 0.75, largeur: 1, hauteur: 0.5 }), { x: 0, y: 0.75, largeur: 0.5, hauteur: 0.25 });
  assert.equal(nettoyerZone({ x: 0.1, y: 0.1, largeur: 0, hauteur: 0.2 }), null);
  assert.equal(nettoyerZone({ x: 0.1, y: 0.1, largeur: -1, hauteur: 0.2 }), null);
  assert.equal(nettoyerZone({ x: "0.1", y: 0.1, largeur: 0.2, hauteur: 0.2 }), null);
  assert.equal(nettoyerZone({ x: 0.1, y: 0.1, largeur: 0.001, hauteur: 0.2 }), null);
  assert.equal(nettoyerZone({ x: 2, y: 0.1, largeur: 0.2, hauteur: 0.2 }), null, "hors de l'image");
  assert.equal(nettoyerZone(null), null);
  const r = interpreterAnalyse({ zones: Array.from({ length: 20 }, () => zone) });
  assert.equal(r.zones.length, 12);
});

test("zones : agrandies d'une marge, sans sortir de l'image", () => {
  const a = agrandirZone({ x: 0.4, y: 0.4, largeur: 0.2, hauteur: 0.2 });
  assert.ok(a.x < 0.4 && a.y < 0.4 && a.largeur > 0.2 && a.hauteur > 0.2);
  const b = agrandirZone({ x: 0, y: 0.9, largeur: 0.3, hauteur: 0.1 });
  assert.equal(b.x, 0);
  assert.ok(b.y + b.hauteur <= 1 + 1e-9);
});

test("description : ni route libre, ni confirmé, ni numéro, ni lien ; coupée proprement", () => {
  assert.equal(nettoyerDescription("Eau sur toute la largeur de la route."), "Eau sur toute la largeur de la route.");
  assert.equal(nettoyerDescription("La route est dégagée."), null);
  assert.equal(nettoyerDescription("Passage praticable avec prudence."), null);
  assert.equal(nettoyerDescription("Accident confirmé sur la RT1."), null);
  assert.equal(nettoyerDescription("Véhicule immatriculé 123 456 NC."), null);
  assert.equal(nettoyerDescription("Voir www.exemple.nc"), null);
  assert.equal(nettoyerDescription(42), null);
  assert.equal(nettoyerDescription("  "), null);
  const longue = nettoyerDescription("Eau boueuse sur la chaussée ".repeat(20));
  assert.ok(longue && longue.length <= 160 && longue.endsWith("…"));
});

test("réponse du serveur relue par le téléphone : même nettoyage", () => {
  assert.equal(lireReponseAnalyse(null), null);
  assert.equal(lireReponseAnalyse("texte"), null);
  const r = lireReponseAnalyse({ type: "travaux", description: "Engins sur la voie de droite.", zones: [zone, { x: 9 }] });
  assert.deepEqual(r, { type: "travaux", description: "Engins sur la voie de droite.", zones: [zone] });
  assert.equal(lireReponseAnalyse({ type: "sos", zones: [] })?.type, null);
});

test("phrase « On dirait … » pour chaque type signalable", () => {
  for (const t of SIGNALABLE_TYPES) assert.ok(PHRASE_PROPOSITION[t]?.length > 3, t);
  assert.equal(PHRASE_PROPOSITION.travaux, "des travaux");
});

test("image reçue : JPEG en base64 seulement, taille limitée", () => {
  const jpeg = "/9j/" + "A".repeat(200);
  assert.equal(imageValide(jpeg), true);
  assert.equal(imageValide("iVBORw0KGgo" + "A".repeat(200)), false, "PNG refusé");
  assert.equal(imageValide("/9j/" + "A".repeat(200) + "<script>"), false);
  assert.equal(imageValide("/9j/AAAA"), false, "trop petite");
  assert.equal(imageValide("/9j/" + "A".repeat(1_600_000)), false, "trop grande");
  assert.equal(imageValide(null), false);
});

test("appel de l'IA : image envoyée, réponse lue ; sans clé ou en erreur, rien", async () => {
  type Corps = { messages: { content: { type: string; source?: { data: string } }[] }[] };
  const recu: { corps: Corps | null } = { corps: null };
  const fetchImpl = (async (_url: string, init: { body: string }) => {
    recu.corps = JSON.parse(init.body) as Corps;
    return new Response(
      JSON.stringify({
        stop_reason: "end_turn",
        content: [
          {
            type: "text",
            text: JSON.stringify({
              evenement: true,
              type: "route_coupee",
              confiance: "haute",
              description: "Arbre tombé en travers de la route.",
              zones: [zone],
            }),
          },
        ],
      }),
      { status: 200 },
    );
  }) as unknown as typeof fetch;
  const r = await analyserPhotoIa("/9j/AAAA", { cle: "essai", fetchImpl });
  assert.deepEqual(r, {
    ok: true,
    analyse: { type: "route_coupee", description: "Arbre tombé en travers de la route.", zones: [zone] },
  });
  assert.ok(recu.corps);
  const contenu = recu.corps.messages[0].content;
  assert.equal(contenu[0].type, "image");
  assert.equal(contenu[0].source?.data, "/9j/AAAA");

  const panne = (async () => new Response("{}", { status: 500 })) as unknown as typeof fetch;
  assert.deepEqual(await analyserPhotoIa("/9j/AAAA", { cle: "essai", fetchImpl: panne }), { ok: false, erreur: "api_500" });
  const sansCle = process.env.ANTHROPIC_API_KEY;
  delete process.env.ANTHROPIC_API_KEY;
  assert.deepEqual(await analyserPhotoIa("/9j/AAAA"), { ok: false, erreur: "ia_non_configuree" });
  if (sansCle) process.env.ANTHROPIC_API_KEY = sansCle;
});
