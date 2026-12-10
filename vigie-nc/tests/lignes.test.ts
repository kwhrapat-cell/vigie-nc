// Lignes d'un transporteur et démonstrations Pro (Païta, SMTI).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  lieuCourt,
  longueurKm,
  messagePropose,
  MESSAGE_VOYAGEURS_MAX,
  niveauLigne,
  pointsSurLigne,
  texteEtatLigne,
  type TypeMessage,
} from "../lib/lignes";
import {
  ANNONCE_DEMO_PAITA,
  DEMO_SOURCE_PAITA,
  LIGNES_RAI_DEMO,
  ORG_DEMO_PAITA,
  ORG_DEMO_SMTI,
  SCENARIO_SUD_OUEST,
} from "../lib/demo-pro";
import { DEMO_EMPRISE_PAITA, DEMO_EMPRISE_SMTI, DEMO_PRO_POSITION } from "../lib/demo";
import { ANNONCE_TEXTE_MAX, ANNONCE_TEXTE_MIN } from "../lib/types";

const INTERDITS = /libre|calme|dégag|sûre?s?\b|sans danger|confirm/i;
const bourail = LIGNES_RAI_DEMO.find((l) => l.id === "bourail")!;
const tontouta = LIGNES_RAI_DEMO.find((l) => l.id === "tontouta")!;

test("tracés : Nouméa → Bourail ≈ 165 km, Nouméa → Tontouta ≈ 40 km", () => {
  assert.ok(Math.abs(longueurKm(bourail.points) - 165) <= 8, `${longueurKm(bourail.points)} km`);
  const t = longueurKm(tontouta.points);
  assert.ok(t >= 30 && t <= 50, `${t} km`);
});

test("points du scénario sur la ligne de Bourail, dans l'ordre de la route", () => {
  const sur = pointsSurLigne(SCENARIO_SUD_OUEST, bourail.points);
  assert.deepEqual(
    sur.map((s) => s.point.place),
    [
      "RT1, Dumbéa",
      "RT1, Val Boisé",
      "RT1, col de la Pirogue",
      "RT1, pont de Saint-Vincent",
      "RT1, radier de Tomo",
      "RT1, La Foa",
      "RT1, Moindou",
    ],
  );
  // Les points de Païta hors RT1 (RM4, VE2) ne sont pas sur la ligne
  assert.ok(!sur.some((s) => /RM4|VE2/.test(s.point.place)));
  assert.equal(niveauLigne(sur), "danger");
  assert.equal(texteEtatLigne(sur), "4 dangers · 3 à surveiller");
});

test("ligne de La Tontouta : pas Tomo ni La Foa", () => {
  const sur = pointsSurLigne(SCENARIO_SUD_OUEST, tontouta.points).map((s) => s.point.place);
  assert.ok(sur.includes("RT1, pont de Saint-Vincent"));
  assert.ok(!sur.includes("RT1, radier de Tomo") && !sur.includes("RT1, La Foa"));
});

test("remontées des chauffeurs du SMTI : toutes sur une ligne", () => {
  for (const p of ORG_DEMO_SMTI.prives) {
    const sur = LIGNES_RAI_DEMO.some((l) => pointsSurLigne([p], l.points).length === 1);
    assert.ok(sur, p.lieu);
  }
});

test("état d'une ligne : jamais « route libre », « Rien de signalé » sans rien", () => {
  assert.equal(niveauLigne([]), "rien");
  assert.equal(texteEtatLigne([]), "Rien de signalé");
  assert.equal(texteEtatLigne([{ danger: false }]), "1 point à surveiller");
  assert.equal(texteEtatLigne([{ danger: true }, { danger: false }, { danger: false }]), "1 danger · 2 à surveiller");
});

test("messages proposés aux voyageurs : courts, sans phrase interdite", () => {
  assert.equal(lieuCourt("RT1, La Foa"), "La Foa");
  assert.equal(lieuCourt(null), null);
  for (const t of ["retard", "deviation", "arret", "suspendue", "info"] as TypeMessage[]) {
    for (const p of [null, { type: "accident" as const, lieu: "RT1, La Foa" }, { type: "inondation" as const, lieu: null }]) {
      const m = messagePropose(t, bourail.nom, p);
      assert.ok(m.length <= MESSAGE_VOYAGEURS_MAX, m);
      assert.doesNotMatch(m, INTERDITS, m);
    }
  }
  assert.equal(
    messagePropose("retard", "Nouméa → Bourail", { type: "accident", lieu: "RT1, La Foa" }),
    "Ligne Nouméa → Bourail : retard possible de 20 à 30 min (accident signalé à La Foa). Merci de votre patience.",
  );
});

test("démo Païta : position, scénario et signalements internes dans le cadre", () => {
  const dans = ([[a, b], [c, d]]: [[number, number], [number, number]], p: { lat: number; lng: number }) =>
    p.lat >= a && p.lat <= c && p.lng >= b && p.lng <= d;
  assert.ok(dans(DEMO_EMPRISE_PAITA, DEMO_PRO_POSITION));
  for (const s of SCENARIO_SUD_OUEST) assert.ok(dans(DEMO_EMPRISE_SMTI, s), s.place);
  for (const p of ORG_DEMO_PAITA.prives) assert.ok(dans(DEMO_EMPRISE_PAITA, p), p.lieu);
});

test("démo Païta : source officielle toujours « (exemple) », annonce valide", () => {
  assert.match(DEMO_SOURCE_PAITA, /\(exemple\)$/);
  for (const s of SCENARIO_SUD_OUEST.filter((x) => x.officialSource)) assert.equal(s.officialSource, DEMO_SOURCE_PAITA);
  assert.ok(ANNONCE_DEMO_PAITA.texte.length >= ANNONCE_TEXTE_MIN && ANNONCE_DEMO_PAITA.texte.length <= ANNONCE_TEXTE_MAX);
  for (const s of SCENARIO_SUD_OUEST) assert.doesNotMatch(`${s.place} ${s.description ?? ""}`, INTERDITS);
  // Adresses des membres : domaine d'exemple, jamais une vraie adresse
  for (const o of [ORG_DEMO_PAITA, ORG_DEMO_SMTI]) for (const m of o.membres) assert.match(m.email, /@exemple\.nc$/);
});
