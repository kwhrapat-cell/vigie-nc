// Vigie NC Organisations : logique de l'espace /org (lib/org.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  codeComplet,
  codeErreurOrg,
  emailValide,
  erreurNom,
  erreurSlug,
  libelleCategorie,
  messageErreurOrg,
  normaliserCode,
  normaliserEmail,
  slugDepuisNom,
  SLUGS_RESERVES,
  suiteSure,
} from "../lib/org";

test("org : l'adresse proposée à partir du nom est valide", () => {
  assert.equal(slugDepuisNom("Ville de Païta"), "ville-de-paita");
  assert.equal(slugDepuisNom("  Société Calédonienne d'Enrobés & Cie  "), "societe-caledonienne-d-enrobes-cie");
  assert.equal(slugDepuisNom("Mont-Dore — Services techniques"), "mont-dore-services-techniques");
  const long = slugDepuisNom("Une très longue raison sociale pour une entreprise de transport en commun");
  assert.ok(long.length <= 40);
  assert.equal(erreurSlug(long), null);
  assert.ok(!long.endsWith("-"));
});

test("org : l'adresse suit les mêmes règles que la base", () => {
  assert.equal(erreurSlug("paita"), null);
  assert.equal(erreurSlug("mont-dore-2"), null);
  assert.notEqual(erreurSlug("ab"), null);
  assert.notEqual(erreurSlug("a".repeat(41)), null);
  assert.notEqual(erreurSlug("Paita"), null);
  assert.notEqual(erreurSlug("païta"), null);
  assert.notEqual(erreurSlug("-paita"), null);
  assert.notEqual(erreurSlug("paita-"), null);
  assert.notEqual(erreurSlug("mont--dore"), null);
  assert.notEqual(erreurSlug("mont dore"), null);
  for (const r of SLUGS_RESERVES) assert.notEqual(erreurSlug(r), null, r);
});

test("org : le nom fait entre 2 et 100 caractères", () => {
  assert.equal(erreurNom("Ville de Païta"), null);
  assert.notEqual(erreurNom(" a "), null);
  assert.notEqual(erreurNom("x".repeat(101)), null);
});

test("org : adresse e-mail et code reçu", () => {
  assert.ok(emailValide("agent@ville-paita.nc"));
  assert.ok(!emailValide("agent@paita"));
  assert.ok(!emailValide("agent paita@ville.nc"));
  assert.equal(normaliserEmail("  Agent@Ville-Paita.NC "), "agent@ville-paita.nc");
  assert.equal(normaliserCode("123 456"), "123456");
  assert.equal(normaliserCode("12-34-56"), "123456");
  assert.equal(normaliserCode("123456789"), "12345678");
  assert.ok(codeComplet("123456"));
  assert.ok(codeComplet("12345678"));
  assert.ok(!codeComplet("12345"));
});

test("org : retour après connexion, jamais vers un autre site", () => {
  assert.equal(suiteSure(null), "/org");
  assert.equal(suiteSure("/org/paita"), "/org/paita");
  assert.equal(suiteSure("/org/invitation?jeton=ab12"), "/org/invitation?jeton=ab12");
  assert.equal(suiteSure("https://exemple.com"), "/org");
  assert.equal(suiteSure("//exemple.com/org"), "/org");
  assert.equal(suiteSure("/org//exemple.com"), "/org");
  assert.equal(suiteSure("/moderation"), "/org");
  assert.equal(suiteSure("/orgs"), "/org");
});

test("org : les erreurs de la base deviennent des phrases claires", () => {
  assert.equal(codeErreurOrg({ message: "creation_reservee", code: "P0001" }), "creation_reservee");
  assert.equal(codeErreurOrg({ message: "compte_requis" }), "compte_requis");
  assert.equal(
    codeErreurOrg({ code: "23505", message: 'duplicate key value violates unique constraint "organizations_slug_key"' }),
    "slug_pris",
  );
  assert.equal(codeErreurOrg({ message: 'violates check constraint "organizations_slug_reserve"' }), "slug_invalide");
  assert.equal(codeErreurOrg({ code: "otp_expired", message: "Token has expired or is invalid" }), "code_invalide");
  assert.equal(codeErreurOrg({ status: 429, message: "email rate limit exceeded" }), "trop_de_demandes");
  assert.equal(codeErreurOrg(new TypeError("Failed to fetch")), "reseau");
  assert.equal(codeErreurOrg(null), "inconnu");
  assert.equal(messageErreurOrg({ message: "bizarre" }, "Repli"), "Repli");
  assert.match(messageErreurOrg({ message: "creation_reservee" }, "Repli"), /phase pilote/);
});

test("org : libellé de catégorie", () => {
  assert.equal(libelleCategorie("commune"), "Commune");
  assert.equal(libelleCategorie("inconnue"), "Autre");
});
