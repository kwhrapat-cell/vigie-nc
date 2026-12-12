// Abonnement des espaces (migration 15) : textes et rappels de lib/org.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  bandeauAbonnement,
  codeErreurOrg,
  dateNoumea,
  dernierJour,
  joursRestants,
  ligneAbonnement,
  messageErreurOrg,
  type EtatAbonnement,
} from "../lib/org";

const MAINTENANT = new Date("2027-01-10T00:00:00Z");
const etat = (e: Partial<EtatAbonnement>): EtatAbonnement => ({
  plan: "pro",
  statut: "actif",
  periode_fin: null,
  acces_jusqu_au: null,
  valide: true,
  ...e,
});

test("abonnement : erreur de la base traduite en clair", () => {
  const err = { message: "abonnement_inactif", code: "P0001" };
  assert.equal(codeErreurOrg(err), "abonnement_inactif");
  assert.match(messageErreurOrg(err, "x"), /consultation seulement/);
});

test("abonnement : date et jours restants à l'heure de Nouméa", () => {
  // 13:00 UTC le 31/12 = 00:00 le 01/01 à Nouméa (UTC+11).
  assert.equal(dateNoumea("2026-12-31T13:00:00Z"), "01/01/2027");
  assert.equal(joursRestants("2027-01-15T00:00:00Z", MAINTENANT), 5);
  assert.equal(joursRestants("2027-01-01T00:00:00Z", MAINTENANT), 0);
  assert.equal(dernierJour("2026-12-31T13:00:00Z"), "31/12/2026");
});

test("abonnement : rien à dire quand tout va bien", () => {
  assert.equal(bandeauAbonnement(null, MAINTENANT), null);
  assert.equal(bandeauAbonnement(etat({}), MAINTENANT), null);
  assert.equal(bandeauAbonnement(etat({ acces_jusqu_au: "2027-06-01T00:00:00Z" }), MAINTENANT), null);
  assert.equal(bandeauAbonnement(etat({ statut: "essai", acces_jusqu_au: "2027-02-01T00:00:00Z" }), MAINTENANT), null);
});

test("abonnement : lecture seule annoncée", () => {
  const b = bandeauAbonnement(etat({ statut: "annule", valide: false }), MAINTENANT);
  assert.equal(b?.ton, "bloque");
  assert.match(b!.texte, /consultation seulement/);
});

test("abonnement : rappels avant la fin", () => {
  const essai = bandeauAbonnement(etat({ statut: "essai", acces_jusqu_au: "2027-01-15T00:00:00Z" }), MAINTENANT);
  assert.equal(essai?.ton, "rappel");
  assert.match(essai!.texte, /Essai gratuit : encore 5 jours/);
  const dernier = bandeauAbonnement(etat({ statut: "essai", acces_jusqu_au: "2027-01-10T12:00:00Z" }), MAINTENANT);
  assert.match(dernier!.texte, /moins d'un jour/);
  // Impayé : toujours prévenu, même loin de la fin du délai de grâce.
  const impaye = bandeauAbonnement(etat({ statut: "impaye", acces_jusqu_au: "2027-03-01T00:00:00Z" }), MAINTENANT);
  assert.match(impaye!.texte, /Paiement en attente/);
});

test("abonnement : ligne des réglages", () => {
  assert.equal(ligneAbonnement(etat({ statut: "pilote", plan: "decouverte" })), "Découverte · Pilote · sans date de fin");
  assert.equal(
    ligneAbonnement(etat({ periode_fin: "2027-12-31T13:00:00Z" })),
    "Pro · Actif · payé jusqu'au 31/12/2027",
  );
  assert.match(ligneAbonnement(etat({ statut: "essai", periode_fin: "2027-01-20T00:00:00Z" })), /Essai gratuit · jusqu'au/);
  assert.match(ligneAbonnement(etat({ statut: "impaye", periode_fin: "2027-01-01T00:00:00Z" })), /échéance du/);
});

test("abonnement : jamais de vocabulaire interdit", () => {
  const textes = [
    bandeauAbonnement(etat({ valide: false }), MAINTENANT)!.texte,
    ligneAbonnement(etat({})),
  ].join(" ");
  assert.doesNotMatch(textes, /route libre|confirmé/i);
});
