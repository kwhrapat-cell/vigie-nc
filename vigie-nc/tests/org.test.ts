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

// ---- Tableau de bord (étape 2b) ----
import {
  champsStatut,
  ligneRole,
  manqueSignalement,
  peutEcrireSignalement,
  peutSupprimerSignalement,
  sourcePublique,
} from "../lib/org";

test("org : rôle affiché sans confusion avec la catégorie", () => {
  assert.equal(ligneRole("commune", "owner"), "Commune — vous êtes propriétaire");
  assert.equal(ligneRole("btp", "viewer"), "BTP, travaux publics — vous êtes lecteur");
});

test("org : droits sur les signalements privés, comme le tableau validé", () => {
  // Créer / modifier
  assert.ok(peutEcrireSignalement("owner", "actif"));
  assert.ok(peutEcrireSignalement("admin", "actif"));
  assert.ok(peutEcrireSignalement("operator", "actif"));
  assert.ok(!peutEcrireSignalement("viewer", "actif"));
  assert.ok(!peutEcrireSignalement("owner", "suspendu"));
  // Supprimer
  assert.ok(peutSupprimerSignalement("owner", "actif", false));
  assert.ok(peutSupprimerSignalement("admin", "actif", false));
  assert.ok(peutSupprimerSignalement("operator", "actif", true));
  assert.ok(!peutSupprimerSignalement("operator", "actif", false));
  assert.ok(!peutSupprimerSignalement("viewer", "actif", true));
  assert.ok(!peutSupprimerSignalement("admin", "suspendu", false));
});

test("org : changer de statut renseigne la date de résolution seulement pour « résolu »", () => {
  const t = new Date("2026-12-08T05:00:00Z");
  assert.deepEqual(champsStatut("resolu", t), { statut: "resolu", resolu_le: "2026-12-08T05:00:00.000Z" });
  assert.deepEqual(champsStatut("en_cours", t), { statut: "en_cours", resolu_le: null });
  assert.deepEqual(champsStatut("ouvert", t), { statut: "ouvert", resolu_le: null });
});

test("org : source des points publics", () => {
  assert.equal(sourcePublique("Ville de Païta"), "officiel");
  assert.equal(sourcePublique(null), "citoyen");
  assert.equal(sourcePublique("  "), "citoyen");
});

test("org : ce qui manque avant d'enregistrer un signalement privé", () => {
  const ok = { type: "travaux", position: { lat: -22.27, lng: 166.45 }, lieu: "RT1", description: "" };
  assert.equal(manqueSignalement(ok), null);
  assert.match(manqueSignalement({ ...ok, type: null }) ?? "", /type/);
  assert.match(manqueSignalement({ ...ok, type: "sos" }) ?? "", /SOS/);
  assert.match(manqueSignalement({ ...ok, position: null }) ?? "", /carte/);
  assert.match(manqueSignalement({ ...ok, position: { lat: 48.85, lng: 2.35 } }) ?? "", /Calédonie/);
  assert.match(manqueSignalement({ ...ok, lieu: "x".repeat(121) }) ?? "", /Lieu/);
  assert.match(manqueSignalement({ ...ok, description: "x".repeat(1001) }) ?? "", /Description/);
});

test("org : refus des règles d'accès traduit en clair", () => {
  assert.equal(codeErreurOrg({ code: "42501", message: 'new row violates row-level security policy for table "org_signalements"' }), "acces_refuse");
  assert.equal(codeErreurOrg({ message: 'violates check constraint "org_signalements_en_nc"' }), "hors_nc");
});

// ---- Membres et invitations (étape 2c) ----
import {
  jetonValide,
  lienInvitation,
  messageInvitation,
  peutGererMembres,
  peutRetirerMembre,
  rolesAttribuables,
  rolesInvitables,
} from "../lib/org";

test("org : qui gère les membres, comme la base", () => {
  assert.ok(peutGererMembres("owner", "actif"));
  assert.ok(peutGererMembres("admin", "actif"));
  assert.ok(!peutGererMembres("operator", "actif"));
  assert.ok(!peutGererMembres("viewer", "actif"));
  assert.ok(!peutGererMembres("owner", "suspendu"));
});

test("org : jamais d'invitation comme propriétaire", () => {
  assert.deepEqual(rolesInvitables("owner"), ["viewer", "operator", "admin"]);
  assert.deepEqual(rolesInvitables("admin"), ["viewer", "operator", "admin"]);
  assert.deepEqual(rolesInvitables("operator"), []);
});

test("org : un admin ne nomme ni ne touche un propriétaire", () => {
  assert.ok(rolesAttribuables("owner", "viewer").includes("owner"));
  assert.ok(!rolesAttribuables("admin", "viewer").includes("owner"));
  assert.deepEqual(rolesAttribuables("admin", "owner"), []);
  assert.deepEqual(rolesAttribuables("operator", "viewer"), []);
  assert.ok(peutRetirerMembre("owner", "owner", false));
  assert.ok(!peutRetirerMembre("admin", "owner", false));
  assert.ok(peutRetirerMembre("admin", "operator", false));
  assert.ok(!peutRetirerMembre("owner", "viewer", true));
  assert.ok(!peutRetirerMembre("viewer", "viewer", false));
});

test("org : lien et message d'invitation", () => {
  const j = "a".repeat(64);
  assert.ok(jetonValide(j));
  assert.ok(!jetonValide("A".repeat(64)));
  assert.ok(!jetonValide("a".repeat(63)));
  assert.ok(!jetonValide(null));
  assert.equal(lienInvitation("https://vigie-nc.com/", j), `https://vigie-nc.com/org/invitation?jeton=${j}`);
  const m = messageInvitation("Commune de Païta", "agent@paita.nc", "https://x/l");
  assert.match(m, /Commune de Païta/);
  assert.match(m, /agent@paita\.nc/);
  assert.match(m, /7 jours/);
});

test("org : erreurs des membres en clair", () => {
  assert.match(messageErreurOrg({ message: "dernier_proprietaire" }, "x"), /propriétaire/);
  assert.match(messageErreurOrg({ message: "invitation_invalide" }, "x"), /lien d'invitation/);
});

test("org : erreurs de territoire (étape 2d) traduites en français", () => {
  assert.equal(codeErreurOrg({ message: "territoire_pris" }), "territoire_pris");
  assert.equal(codeErreurOrg({ message: "territoire_inconnu" }), "territoire_inconnu");
  assert.equal(codeErreurOrg({ message: "territoire_inattendu" }), "territoire_inattendu");
  assert.equal(
    codeErreurOrg({ code: "23514", message: 'new row for relation "organizations" violates check constraint "organizations_territoire_categorie"' }),
    "territoire_fixe",
  );
  assert.equal(
    codeErreurOrg({ code: "23505", message: 'duplicate key value violates unique constraint "organizations_une_par_commune"' }),
    "territoire_pris",
  );
  assert.equal(codeErreurOrg({ code: "23505", message: 'duplicate key value violates unique constraint "organizations_slug_key"' }), "slug_pris");
  assert.match(messageErreurOrg({ message: "territoire_pris" }, "x"), /déjà son espace/);
});
