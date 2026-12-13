"use client";

// Vigie NC Organisations · connexion et lectures de l'espace /org (étape 2a).
//
// ⚠️ Connexion SÉPARÉE de l'appli publique : son propre client Supabase,
// rangé sous une autre clé du navigateur (« vigie-nc-org »). La session
// anonyme du citoyen (lib/session.ts, ses signalements, ses votes) n'est
// donc jamais remplacée ni effacée quand quelqu'un se connecte ou se
// déconnecte ici. Ce client n'ouvre JAMAIS de session anonyme.
//
// Connexion par code à 6 chiffres reçu par e-mail (pas de mot de passe ;
// les comptes qui en ont un, comme ceux de Païta, reçoivent aussi le code).
// Réglages Supabase : modèle d'e-mail « Magic Link » avec {{ .Token }},
// envoi par Brevo (SMTP) — voir CLAUDE.md.

import { lireIndices, type IndiceLieu } from "@/lib/lieu-photo";
import { lireDonnees, lireTexteEnregistre, type DonneesRapport, type GenreRapport, type TexteRapport } from "@/lib/rapport";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { demoActive } from "./demo";
import {
  champsStatut,
  normaliserEmail,
  type EtatAbonnement,
  type OrgCategorie,
  type OrgRole,
  type OrgStatut,
  type StatutSignalement,
} from "./org";
import type { ReportType } from "./types";
import { genreTerritoire, lireGeo, type Province, type Territoire, type TerritoireChoix } from "./territoire";
import { getTurnstileToken, turnstileConfigured } from "./turnstile";

const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
const cle = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

let client: SupabaseClient | null | undefined;

/** Le client de l'espace organisation (null sans configuration ou en démo). */
export function orgSupabase(): SupabaseClient | null {
  if (client !== undefined) return client;
  client =
    url && cle && typeof window !== "undefined" && !demoActive()
      ? createClient(url, cle, {
          auth: {
            storageKey: "vigie-nc-org",
            persistSession: true,
            autoRefreshToken: true,
            detectSessionInUrl: false,
          },
        })
      : null;
  return client;
}

function requis(): SupabaseClient {
  const c = orgSupabase();
  if (!c) throw new Error("service_indisponible");
  return c;
}

export interface CompteOrg {
  id: string;
  email: string;
}

/** Le compte connecté à l'espace organisation, ou null. */
export async function compteConnecte(): Promise<CompteOrg | null> {
  const c = orgSupabase();
  if (!c) return null;
  const { data } = await c.auth.getSession();
  const u = data.session?.user;
  if (!u || u.is_anonymous || !u.email) return null;
  return { id: u.id, email: u.email };
}

/** Envoie le code de connexion à cette adresse (crée le compte s'il n'existe pas). */
export async function envoyerCode(email: string): Promise<void> {
  const captchaToken = turnstileConfigured ? await getTurnstileToken() : undefined;
  const { error } = await requis().auth.signInWithOtp({
    email: normaliserEmail(email),
    options: { shouldCreateUser: true, captchaToken },
  });
  if (error) throw error;
}

/** Vérifie le code reçu ; ouvre la session de l'espace organisation. */
export async function verifierCode(email: string, code: string): Promise<CompteOrg> {
  const { data, error } = await requis().auth.verifyOtp({
    email: normaliserEmail(email),
    token: code,
    type: "email",
  });
  if (error) throw error;
  const u = data.user;
  if (!u?.email) throw new Error("code_invalide");
  return { id: u.id, email: u.email };
}

/** Déconnexion de l'espace organisation seulement (rien ne change pour l'appli publique). */
export async function deconnecter(): Promise<void> {
  const c = orgSupabase();
  if (c) await c.auth.signOut({ scope: "local" });
}

export interface MonOrganisation {
  id: string;
  slug: string;
  nom: string;
  categorie: OrgCategorie;
  statut: OrgStatut;
  role: OrgRole;
  /** Territoire officiel (étape 2d) : code de commune (988xx) ou province. */
  commune_code: string | null;
  province: Province | null;
}

interface LigneMembre {
  role: OrgRole;
  organizations: Omit<MonOrganisation, "role"> | null;
}

/** Les organisations dont je suis membre (la base ne montre que les miennes). */
export async function mesOrganisations(moi: string): Promise<MonOrganisation[]> {
  const { data, error } = await requis()
    .from("memberships")
    .select("role, organizations(id, slug, nom, categorie, statut, commune_code, province)")
    .eq("user_id", moi);
  if (error) throw error;
  return ((data ?? []) as unknown as LigneMembre[])
    .filter((l) => l.organizations)
    .map((l) => ({ ...(l.organizations as NonNullable<LigneMembre["organizations"]>), role: l.role }))
    .sort((a, b) => a.nom.localeCompare(b.nom, "fr"));
}

/** Ce compte peut-il créer une organisation ? (liste tenue par l'équipe, migration 06) */
export async function peutCreer(): Promise<boolean> {
  const { data, error } = await requis().rpc("org_peut_creer");
  if (error) return false;
  return data === true;
}

/** Crée l'espace ; `territoire` : code de commune ou province (obligatoire pour ces catégories). */
export async function creerOrganisation(
  slug: string,
  nom: string,
  categorie: OrgCategorie,
  territoire: string | null = null,
): Promise<string> {
  const { data, error } = await requis().rpc("org_creer", {
    p_slug: slug.trim(),
    p_nom: nom.trim(),
    p_categorie: categorie,
    p_territoire: genreTerritoire(categorie) ? territoire : null,
  });
  if (error) throw error;
  return data as string;
}

/** Communes et provinces proposées à la création (déjà prises : marquées). */
export async function territoiresLibres(): Promise<{ communes: TerritoireChoix[]; provinces: TerritoireChoix[] }> {
  const { data, error } = await requis().rpc("org_territoires_libres");
  if (error) throw error;
  const lignes = (data ?? []) as (TerritoireChoix & { genre: string })[];
  const choix = (genre: string) =>
    lignes
      .filter((l) => l.genre === genre)
      .map(({ code, nom, province, pris }) => ({ code, nom, province, pris }))
      .sort((a, b) => a.nom.localeCompare(b.nom, "fr"));
  return { communes: choix("commune"), provinces: choix("province") };
}

/** Contour du territoire de l'organisation (null : elle n'en a pas). */
export async function territoireOrganisation(orgId: string): Promise<Territoire | null> {
  const { data, error } = await requis().rpc("org_territoire", { p_org: orgId });
  if (error) throw error;
  if (!data || typeof data !== "object") return null;
  const t = data as { genre?: unknown; code?: unknown; nom?: unknown; geo?: unknown };
  const geo = lireGeo(t.geo);
  if (!geo || (t.genre !== "commune" && t.genre !== "province") || typeof t.code !== "string" || typeof t.nom !== "string") {
    return null;
  }
  return { genre: t.genre, code: t.code, nom: t.nom, geo };
}

/**
 * État de l'abonnement (migration 15), lisible par tous les membres
 * (null : pas d'abonnement, ou pas membre).
 */
export async function etatAbonnement(orgId: string): Promise<EtatAbonnement | null> {
  const { data, error } = await requis().rpc("org_abonnement_etat", { p_org: orgId });
  if (error) throw error;
  const ligne = (Array.isArray(data) ? data[0] : data) as EtatAbonnement | undefined;
  return ligne && typeof ligne.valide === "boolean" ? ligne : null;
}

/** Une de mes organisations par son adresse, avec mon rôle (null : pas membre ou introuvable). */
export async function monOrganisation(slug: string, moi: string): Promise<MonOrganisation | null> {
  const liste = await mesOrganisations(moi);
  return liste.find((o) => o.slug === slug) ?? null;
}

// ---------------------------------------------------------------------
// Signalements PRIVÉS (étape 2b) : table org_signalements, lue et écrite
// directement ; les règles d'accès de la base (migration 05) filtrent.
// ---------------------------------------------------------------------

export interface SignalementPrive {
  id: string;
  type: Exclude<ReportType, "sos">;
  lat: number;
  lng: number;
  lieu: string | null;
  description: string | null;
  statut: StatutSignalement;
  resolu_le: string | null;
  created_by: string | null;
  created_at: string;
  updated_at: string;
}

const COLONNES_SIG = "id, type, lat, lng, lieu, description, statut, resolu_le, created_by, created_at, updated_at";

/** Les signalements privés de l'organisation (les 200 plus récents). */
export async function signalementsPrives(orgId: string): Promise<SignalementPrive[]> {
  const { data, error } = await requis()
    .from("org_signalements")
    .select(COLONNES_SIG)
    .eq("organization_id", orgId)
    .order("created_at", { ascending: false })
    .limit(200);
  if (error) throw error;
  return (data ?? []) as SignalementPrive[];
}

export interface NouveauSignalementPrive {
  type: Exclude<ReportType, "sos">;
  lat: number;
  lng: number;
  lieu: string;
  description: string;
}

export async function creerSignalementPrive(orgId: string, s: NouveauSignalementPrive): Promise<SignalementPrive> {
  const { data, error } = await requis()
    .from("org_signalements")
    .insert({
      organization_id: orgId,
      type: s.type,
      lat: s.lat,
      lng: s.lng,
      lieu: s.lieu.trim() || null,
      description: s.description.trim() || null,
    })
    .select(COLONNES_SIG)
    .single();
  if (error) throw error;
  return data as SignalementPrive;
}

export async function changerStatutSignalement(id: string, statut: StatutSignalement): Promise<void> {
  const { data, error } = await requis().from("org_signalements").update(champsStatut(statut)).eq("id", id).select("id");
  if (error) throw error;
  // Rien de modifié : la base a refusé (rôle, organisation suspendue).
  if (!data || data.length === 0) throw new Error("acces_refuse");
}

export async function supprimerSignalementPrive(id: string): Promise<void> {
  const { data, error } = await requis().from("org_signalements").delete().eq("id", id).select("id");
  if (error) throw error;
  if (!data || data.length === 0) throw new Error("acces_refuse");
}

// ---------------------------------------------------------------------
// Membres, invitations, réglages (étape 2c). La base vérifie chaque
// action (fonctions org_* de la migration 05, org_membres de la 07).
// ---------------------------------------------------------------------

export interface Membre {
  user_id: string;
  email: string;
  role: OrgRole;
  membre_depuis: string;
  est_moi: boolean;
}

export async function membres(orgId: string): Promise<Membre[]> {
  const { data, error } = await requis().rpc("org_membres", { p_org: orgId });
  if (error) throw error;
  return (data ?? []) as Membre[];
}

export interface InvitationEnAttente {
  id: string;
  email: string;
  role: OrgRole;
  created_at: string;
  expires_at: string;
}

/** Invitations en attente (visibles des propriétaires et admins seulement). */
export async function invitationsEnAttente(orgId: string): Promise<InvitationEnAttente[]> {
  const { data, error } = await requis()
    .from("invitations")
    .select("id, email, role, created_at, expires_at")
    .eq("organization_id", orgId)
    .is("accepted_at", null)
    .is("revoked_at", null)
    .gt("expires_at", new Date().toISOString())
    .order("created_at", { ascending: false });
  if (error) throw error;
  return (data ?? []) as InvitationEnAttente[];
}

/** Crée l'invitation ; renvoie le jeton à mettre dans le lien (montré une seule fois). */
export async function inviter(orgId: string, email: string, role: OrgRole): Promise<string> {
  const { data, error } = await requis().rpc("org_inviter", {
    p_org: orgId,
    p_email: normaliserEmail(email),
    p_role: role,
  });
  if (error) throw error;
  return data as string;
}

export async function retirerInvitation(id: string): Promise<void> {
  const { error } = await requis().rpc("org_retirer_invitation", { p_invitation: id });
  if (error) throw error;
}

export async function accepterInvitation(jeton: string): Promise<string> {
  const { data, error } = await requis().rpc("org_accepter_invitation", { p_jeton: jeton });
  if (error) throw error;
  return data as string;
}

export async function changerRole(orgId: string, userId: string, role: OrgRole): Promise<void> {
  const { error } = await requis().rpc("org_changer_role", { p_org: orgId, p_user: userId, p_role: role });
  if (error) throw error;
}

export async function retirerMembre(orgId: string, userId: string): Promise<void> {
  const { error } = await requis().rpc("org_retirer_membre", { p_org: orgId, p_user: userId });
  if (error) throw error;
}

export async function quitter(orgId: string): Promise<void> {
  const { error } = await requis().rpc("org_quitter", { p_org: orgId });
  if (error) throw error;
}

/** Nom et catégorie (propriétaires et admins ; l'adresse /org/<slug> ne change pas). */
export async function modifierOrganisation(orgId: string, nom: string, categorie: OrgCategorie): Promise<void> {
  const { data, error } = await requis()
    .from("organizations")
    .update({ nom: nom.trim(), categorie })
    .eq("id", orgId)
    .select("id");
  if (error) throw error;
  if (!data || data.length === 0) throw new Error("acces_refuse");
}

// ---------------------------------------------------------------------
// Publier sur la carte PUBLIQUE (étape 3a, migration 11).
// ---------------------------------------------------------------------

export interface Publication {
  id: string;
  type: Exclude<ReportType, "sos">;
  lieu: string | null;
  description: string | null;
  lat: number;
  lng: number;
  created_at: string;
  expires_at: string;
  fin_annoncee: string | null;
  confirmations: number;
  actif: boolean;
  publie_le: string;
  par: string | null;
}

export interface NouvellePublication {
  type: Exclude<ReportType, "sos">;
  lat: number;
  lng: number;
  lieu: string;
  description: string;
  dureeH: number;
  fin: string | null;
  prevenir: boolean;
}

/** Met un point « Vérifié » sur la carte publique ; « verifie_existant » : un signalement tout proche est devenu vérifié. */
export async function publierOfficiel(
  orgId: string,
  p: NouvellePublication,
): Promise<{ id: string; resultat: "cree" | "verifie_existant" }> {
  const { data, error } = await requis().rpc("org_publier_officiel", {
    p_org: orgId,
    p_type: p.type,
    p_lat: p.lat,
    p_lng: p.lng,
    p_lieu: p.lieu.trim(),
    p_description: p.description.trim() || null,
    p_duree_h: p.dureeH,
    p_fin: p.fin,
    p_prevenir: p.prevenir,
  });
  if (error) throw error;
  return data as { id: string; resultat: "cree" | "verifie_existant" };
}

/** Points publiés par l'espace : en cours, ou finis depuis moins de 24 h. */
export async function publicationsOrg(orgId: string): Promise<Publication[]> {
  const { data, error } = await requis().rpc("org_publications_liste", { p_org: orgId });
  if (error) throw error;
  return (Array.isArray(data) ? data : []) as Publication[];
}

/** Retire de la carte publique un point publié par l'espace. */
export async function terminerPublication(orgId: string, reportId: string): Promise<void> {
  const { error } = await requis().rpc("org_terminer_publication", { p_org: orgId, p_report_id: reportId });
  if (error) throw error;
}

// ---------------------------------------------------------------------
// Annonces de l'espace (migration 13) : bandeau des habitants du territoire.
// ---------------------------------------------------------------------

export interface AnnonceOrg {
  id: string;
  niveau: "info" | "vigilance" | "urgence";
  texte: string;
  source: string | null;
  created_at: string;
  expires_at: string;
  retiree_at: string | null;
  actif: boolean;
  notifier: boolean;
  envoyee: boolean;
  par: string | null;
}

export interface AnnoncesOrg {
  annonces: AnnonceOrg[];
  publiees_24h: number;
  notifiees_24h: number;
  /** Téléphones abonnés aux alertes dont la zone touche le territoire. */
  abonnes: number;
}

export async function annoncesOrg(orgId: string): Promise<AnnoncesOrg> {
  const { data, error } = await requis().rpc("org_annonces_liste", { p_org: orgId });
  if (error) throw error;
  const d = (data ?? {}) as Partial<AnnoncesOrg>;
  return {
    annonces: Array.isArray(d.annonces) ? d.annonces : [],
    publiees_24h: Number(d.publiees_24h) || 0,
    notifiees_24h: Number(d.notifiees_24h) || 0,
    abonnes: Number(d.abonnes) || 0,
  };
}

export async function publierAnnonce(
  orgId: string,
  a: { niveau: AnnonceOrg["niveau"]; texte: string; dureeH: number; notifier: boolean },
): Promise<{ id: string; notifiee: boolean }> {
  const { data, error } = await requis().rpc("org_annonce_publier", {
    p_org: orgId,
    p_niveau: a.niveau,
    p_texte: a.texte.trim(),
    p_duree_h: a.dureeH,
    p_notifier: a.notifier,
  });
  if (error) throw error;
  return data as { id: string; notifiee: boolean };
}

export async function retirerAnnonce(orgId: string, annonceId: string): Promise<void> {
  const { error } = await requis().rpc("org_annonce_retirer", { p_org: orgId, p_annonce_id: annonceId });
  if (error) throw error;
}

// ---------------------------------------------------------------------
// Lieu d'une photo SANS position GPS, lu par l'IA (migration 16, espaces
// payants ou en essai). Le téléphone envoie une copie réduite, sans
// métadonnées ; la route renvoie seulement des noms à chercher.

export async function lireLieuPhoto(orgId: string, imageBase64: string): Promise<IndiceLieu[]> {
  const c = requis();
  const { data } = await c.auth.getSession();
  const jeton = data.session?.access_token;
  if (!jeton) throw new Error("compte_requis");
  let res: Response;
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 12000);
    res = await fetch("/api/org/lieu-photo", {
      method: "POST",
      signal: controller.signal,
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${jeton}` },
      body: JSON.stringify({ org: orgId, image: imageBase64 }),
    });
    clearTimeout(timer);
  } catch {
    throw new Error("reseau");
  }
  const corps = (await res.json().catch(() => null)) as { erreur?: unknown } | null;
  if (!res.ok) {
    const code = typeof corps?.erreur === "string" ? corps.erreur : "";
    throw new Error(code || "ia_indisponible");
  }
  return lireIndices(corps);
}

// ---------------------------------------------------------------------
// Rapport du territoire (migration 17, formule Pro ou essai).

export interface RapportOrg {
  id: string;
  genre: GenreRapport;
  debut: string;
  fin: string;
  statut: "en_cours" | "pret" | "echec";
  donnees: DonneesRapport | null;
  texte: TexteRapport | null;
  created_at: string;
}

/** Les rapports de l'espace (12 mois, 60 au plus), du plus récent au plus ancien. */
export async function rapportsOrg(orgId: string): Promise<RapportOrg[]> {
  const { data, error } = await requis().rpc("org_rapports_liste", { p_org: orgId });
  if (error) throw error;
  return ((data ?? []) as Record<string, unknown>[]).map((r) => ({
    id: String(r.id),
    genre: r.genre === "situation" ? "situation" : "semaine",
    debut: String(r.debut),
    fin: String(r.fin),
    statut: r.statut === "pret" || r.statut === "echec" ? r.statut : "en_cours",
    donnees: lireDonnees(r.donnees),
    texte: lireTexteEnregistre(r.texte),
    created_at: String(r.created_at),
  }));
}

/** Demande un rapport (20 à 40 s : la base calcule, l'IA rédige). */
export async function demanderRapport(orgId: string, genre: GenreRapport): Promise<void> {
  const c = requis();
  const { data } = await c.auth.getSession();
  const jeton = data.session?.access_token;
  if (!jeton) throw new Error("compte_requis");
  let res: Response;
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 65000);
    res = await fetch("/api/org/rapport", {
      method: "POST",
      signal: controller.signal,
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${jeton}` },
      body: JSON.stringify({ org: orgId, genre }),
    });
    clearTimeout(timer);
  } catch {
    throw new Error("reseau");
  }
  if (!res.ok) {
    const corps = (await res.json().catch(() => null)) as { erreur?: unknown } | null;
    throw new Error(typeof corps?.erreur === "string" ? corps.erreur : "inconnu");
  }
}
