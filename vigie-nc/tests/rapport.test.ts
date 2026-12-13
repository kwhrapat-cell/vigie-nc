// Rapport du territoire (lib/rapport.ts, ecrireRapportIa de lib/ia.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { ecrireRapportIa, IA_MODELE_RAPPORT, texteRapportPermis } from "../lib/ia";
import {
  lireDonnees,
  lireTexteRapport,
  libelleNiveau,
  messageRapport,
  rapportInclus,
  titreRapport,
  variation,
} from "../lib/rapport";

const BRUT = {
  territoire: "Païta",
  debut: "2026-12-06T19:00:00Z",
  fin: "2026-12-13T19:00:00Z",
  total: 7,
  total_avant: 4,
  categories: [
    { type: "inondation", n: 4, avant: 1 },
    { type: "chaussee_degradee", n: 3, avant: 3 },
  ],
  repetes: [{ type: "inondation", lieu: "Radier <de> la Tontouta", fois: 3, signalements: 5, derniere: "2026-12-12T08:00:00Z" }],
  en_cours: [{ type: "inondation", lieu: "Radier de la Tontouta", depuis: "2026-12-13T06:00:00Z", niveau: "plusieurs" }],
  chantiers: [{ lieu: "RT1", fin: "2026-12-20", source: "Province Sud" }],
  publications: 2,
  annonces: 1,
  prives_ouverts: 3,
};

test("formule : essai, pilote, Pro et Entreprise ; jamais sans abonnement valide", () => {
  assert.equal(rapportInclus("decouverte", "essai", true), true);
  assert.equal(rapportInclus("decouverte", "pilote", true), true);
  assert.equal(rapportInclus("pro", "actif", true), true);
  assert.equal(rapportInclus("entreprise", "impaye", true), true);
  assert.equal(rapportInclus("decouverte", "actif", true), false);
  assert.equal(rapportInclus("pro", "actif", false), false);
  assert.equal(rapportInclus(undefined, undefined, false), false);
});

test("chiffres : lecture prudente de la réponse de la base", () => {
  const d = lireDonnees(BRUT);
  assert.ok(d);
  assert.equal(d.total, 7);
  assert.equal(d.en_cours[0].niveau, "plusieurs");
  assert.equal(lireDonnees({ ...BRUT, en_cours: [{ type: "accident", niveau: "confirme" }] })?.en_cours[0].niveau, "signale");
  assert.equal(lireDonnees({ total: 3 }), null);
  assert.equal(lireDonnees(null), null);
  assert.equal(lireDonnees({ ...BRUT, total: -4 })?.total, 0);
});

test("message à l'IA : chiffres et lieux seulement, balises neutralisées", () => {
  const m = messageRapport(lireDonnees(BRUT)!, "semaine");
  assert.match(m, /Signalements sur la période : 7 \(période d'avant de même durée : 4\)/);
  assert.match(m, /Inondation : 4 \(avant : 1\)/);
  assert.match(m, /3 jours différents, 5 signalements/);
  assert.match(m, /niveau : Plusieurs signalements/);
  assert.match(m, /Radier de la Tontouta/);
  assert.equal((m.match(/</g) ?? []).length, 2, "seules les balises du rapport");
  assert.doesNotMatch(m, /confirm/i);
});

test("textes de l'écran : niveaux, variation, titre", () => {
  assert.equal(libelleNiveau("verifie"), "Vérifié");
  assert.equal(libelleNiveau("plusieurs"), "Plusieurs signalements");
  assert.equal(variation(7, 4, "semaine"), "+3 par rapport à la semaine d'avant");
  assert.equal(variation(2, 5, "situation"), "−3 par rapport aux 6 heures d'avant");
  assert.equal(variation(3, 3, "semaine"), "autant que la semaine d'avant");
  assert.equal(titreRapport("semaine", BRUT.debut, BRUT.fin), "Semaine du 7 au 14 décembre");
  assert.match(titreRapport("situation", "2026-12-13T01:00:00Z", "2026-12-13T07:00:00Z"), /^Point de situation · 13 décembre, 12:00 → 18:00$/);
});

test("texte de l'IA : jamais « route libre », ni « confirmé », ni numéro ; résumé refusé = pas de texte", () => {
  const sortie = {
    resume: "Sept signalements cette semaine, dont quatre inondations, contre quatre la semaine d'avant.",
    points: ["Le radier de la Tontouta a été signalé inondé 3 jours différents.", "La route est dégagée après le pont.", "Appelez le 27 12 34 56."],
    priorites: [{ lieu: "Radier de la Tontouta", raison: "Inondé 3 jours différents en 90 jours." }, { lieu: "RT1", raison: "Signalement confirmé par 3 personnes." }],
    annonce: "Pluies : le radier de la Tontouta a déjà été inondé plusieurs fois. Prudence.",
  };
  const t = lireTexteRapport(sortie, texteRapportPermis);
  assert.ok(t);
  assert.equal(t.points.length, 1);
  assert.equal(t.priorites.length, 1);
  assert.ok(t.annonce);
  assert.equal(lireTexteRapport({ ...sortie, resume: "Tout est calme, routes libres sur la commune." }, texteRapportPermis), null);
  assert.equal(lireTexteRapport({ ...sortie, annonce: "court" }, texteRapportPermis)?.annonce, null);
});

test("appel de l'IA : Sonnet, effort bas, sortie JSON ; panne = échec sans exception", async () => {
  let corps: Record<string, unknown> = {};
  const fetchImpl = (async (_url: string, init: { body: string }) => {
    corps = JSON.parse(init.body) as Record<string, unknown>;
    return new Response(
      JSON.stringify({
        stop_reason: "end_turn",
        content: [{ type: "text", text: JSON.stringify({ resume: "Rien n'a été signalé cette semaine sur Païta.", points: [], priorites: [], annonce: null }) }],
      }),
      { status: 200 },
    );
  }) as unknown as typeof fetch;
  const r = await ecrireRapportIa(lireDonnees(BRUT)!, "semaine", { cle: "essai", fetchImpl });
  assert.equal(corps.model, IA_MODELE_RAPPORT);
  assert.equal((corps.output_config as { effort?: string }).effort, "low");
  assert.ok(r.ok && r.texte.resume.startsWith("Rien n'a été signalé"));
  const panne = (async () => new Response("", { status: 529 })) as unknown as typeof fetch;
  assert.deepEqual(await ecrireRapportIa(lireDonnees(BRUT)!, "semaine", { cle: "essai", fetchImpl: panne }), { ok: false, erreur: "api_529" });
});
