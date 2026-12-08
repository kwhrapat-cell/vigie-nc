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

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { demoActive } from "./demo";
import {
  champsStatut,
  normaliserEmail,
  type OrgCategorie,
  type OrgRole,
  type OrgStatut,
  type StatutSignalement,
} from "./org";
import type { ReportType } from "./types";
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
}

interface LigneMembre {
  role: OrgRole;
  organizations: { id: string; slug: string; nom: string; categorie: OrgCategorie; statut: OrgStatut } | null;
}

/** Les organisations dont je suis membre (la base ne montre que les miennes). */
export async function mesOrganisations(moi: string): Promise<MonOrganisation[]> {
  const { data, error } = await requis()
    .from("memberships")
    .select("role, organizations(id, slug, nom, categorie, statut)")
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

export async function creerOrganisation(slug: string, nom: string, categorie: OrgCategorie): Promise<string> {
  const { data, error } = await requis().rpc("org_creer", {
    p_slug: slug.trim(),
    p_nom: nom.trim(),
    p_categorie: categorie,
  });
  if (error) throw error;
  return data as string;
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
