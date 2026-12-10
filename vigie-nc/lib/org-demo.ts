"use client";

// Démonstrations de l'espace Pro (décision de Patrice du 10/12/2026) : les
// fonctions de lib/org-client.ts quand une démo Païta ou SMTI est lancée
// dans l'onglet (lib/demo.ts). Tout est en mémoire : rien n'est lu ni écrit
// dans la vraie base, tout disparaît en quittant ou en rechargeant. Les
// points publiés vont dans la carte de démonstration (lib/demo-store.ts),
// visibles aussitôt côté habitants, dans le même onglet.

import { chargerContours } from "./contours-communes";
import { demoScenario, DEMO_SMTI } from "./demo";
import { LIGNES_RAI_DEMO, ORG_DEMO_PAITA, ORG_DEMO_SMTI, type LigneDemo, type OrgDemo } from "./demo-pro";
import {
  annoncesPro,
  demoPublierAnnonce,
  demoPublierOfficiel,
  demoPublies,
  demoRetirerAnnonce,
  demoTerminerOfficiel,
} from "./demo-store";
import { champsStatut, type OrgCategorie, type OrgRole, type StatutSignalement } from "./org";
import type {
  AnnonceOrg,
  AnnoncesOrg,
  CompteOrg,
  InvitationEnAttente,
  Membre,
  MonOrganisation,
  NouveauSignalementPrive,
  NouvellePublication,
  Publication,
  SignalementPrive,
} from "./org-client";
import type { Territoire } from "./territoire";

const MIN = 60_000;
const MOI = "demo-moi";

/** Erreur des actions impossibles pendant la démonstration. */
export const ERREUR_DEMO = "demo_lecture_seule";

function modele(): OrgDemo {
  return demoScenario() === DEMO_SMTI ? ORG_DEMO_SMTI : ORG_DEMO_PAITA;
}

const idOrg = () => `demo-org-${modele().slug}`;

interface Etat {
  nom: string;
  categorie: OrgCategorie;
  prives: SignalementPrive[];
  membres: Membre[];
  invitations: InvitationEnAttente[];
  /** Heure de publication et auteur, par point publié pendant la démo. */
  publies: Map<string, { le: string; par: string }>;
  messages: MessageVoyageurs[];
}

let etat: Etat | null = null;

function lireEtat(): Etat {
  if (etat) return etat;
  const o = modele();
  const now = Date.now();
  const iso = (min: number) => new Date(now - min * MIN).toISOString();
  const ids = o.membres.map((_, i) => (i === 0 ? MOI : `demo-membre-${i}`));
  etat = {
    nom: o.nom,
    categorie: o.categorie,
    prives: o.prives.map((p, i) => ({
      id: `demo-prive-${i + 1}`,
      type: p.type,
      lat: p.lat,
      lng: p.lng,
      lieu: p.lieu,
      description: p.description,
      statut: p.statut,
      resolu_le: p.statut === "resolu" ? iso(10) : null,
      created_by: p.par < 0 ? MOI : (ids[p.par] ?? null),
      created_at: iso(p.ageMin),
      updated_at: iso(Math.min(p.ageMin, 30)),
    })),
    membres: o.membres.map((m, i) => ({
      user_id: ids[i],
      email: m.email,
      role: m.role,
      membre_depuis: iso(m.depuisJours * 24 * 60),
      est_moi: i === 0,
    })),
    invitations: [],
    publies: new Map(),
    messages: [],
  };
  return etat;
}

function monOrg(): MonOrganisation {
  const o = modele();
  const e = lireEtat();
  return {
    id: idOrg(),
    slug: o.slug,
    nom: e.nom,
    categorie: e.categorie,
    statut: "actif",
    role: "owner",
    commune_code: o.commune_code,
    province: o.commune_code ? "sud" : null,
  };
}

/** Source affichée sur la carte : le nom de l'espace, toujours marqué « (exemple) ». */
function source(): string {
  return `${lireEtat().nom} (exemple)`;
}

export const DEMO_COMPTE: CompteOrg = { id: MOI, email: "vous@exemple.nc" };

export async function compteConnecte(): Promise<CompteOrg> {
  return DEMO_COMPTE;
}

export async function mesOrganisations(): Promise<MonOrganisation[]> {
  return [monOrg()];
}

export async function monOrganisation(slug: string): Promise<MonOrganisation | null> {
  return slug === modele().slug ? monOrg() : null;
}

/** Contour officiel de Païta (même fichier que les téléphones) ; SMTI : pas de territoire. */
export async function territoireOrganisation(): Promise<Territoire | null> {
  const code = modele().commune_code;
  if (!code) return null;
  const contours = await chargerContours();
  const c = contours?.find((x) => x.code === code);
  return c ? { genre: "commune", code, nom: "Païta", geo: c.geo } : null;
}

export async function signalementsPrives(): Promise<SignalementPrive[]> {
  return [...lireEtat().prives].sort((a, b) => b.created_at.localeCompare(a.created_at));
}

export async function creerSignalementPrive(s: NouveauSignalementPrive): Promise<SignalementPrive> {
  const now = new Date().toISOString();
  const nouveau: SignalementPrive = {
    id: `demo-prive-${Date.now()}`,
    type: s.type,
    lat: s.lat,
    lng: s.lng,
    lieu: s.lieu.trim() || null,
    description: s.description.trim() || null,
    statut: "ouvert",
    resolu_le: null,
    created_by: MOI,
    created_at: now,
    updated_at: now,
  };
  lireEtat().prives.unshift(nouveau);
  return nouveau;
}

export async function changerStatutSignalement(id: string, statut: StatutSignalement): Promise<void> {
  const s = lireEtat().prives.find((x) => x.id === id);
  if (!s) throw new Error("acces_refuse");
  Object.assign(s, champsStatut(statut), { updated_at: new Date().toISOString() });
}

export async function supprimerSignalementPrive(id: string): Promise<void> {
  const e = lireEtat();
  e.prives = e.prives.filter((x) => x.id !== id);
}

export async function membres(): Promise<Membre[]> {
  return lireEtat().membres;
}

export async function invitationsEnAttente(): Promise<InvitationEnAttente[]> {
  return lireEtat().invitations;
}

export async function inviter(email: string, role: OrgRole): Promise<string> {
  const now = Date.now();
  lireEtat().invitations.unshift({
    id: `demo-invitation-${now}`,
    email: email.trim().toLowerCase(),
    role,
    created_at: new Date(now).toISOString(),
    expires_at: new Date(now + 7 * 24 * 60 * MIN).toISOString(),
  });
  // Jeton factice : le lien ne mène à rien (aucun compte n'est créé en démo).
  return `demo-${now.toString(36)}`;
}

export async function retirerInvitation(id: string): Promise<void> {
  const e = lireEtat();
  e.invitations = e.invitations.filter((x) => x.id !== id);
}

export async function changerRole(userId: string, role: OrgRole): Promise<void> {
  const m = lireEtat().membres.find((x) => x.user_id === userId);
  if (m) m.role = role;
}

export async function retirerMembre(userId: string): Promise<void> {
  const e = lireEtat();
  e.membres = e.membres.filter((x) => x.user_id !== userId);
}

export async function modifierOrganisation(nom: string, categorie: OrgCategorie): Promise<void> {
  const e = lireEtat();
  e.nom = nom.trim() || e.nom;
  e.categorie = categorie;
}

export async function publierOfficiel(p: NouvellePublication): Promise<{ id: string; resultat: "cree" | "verifie_existant" }> {
  const r = demoPublierOfficiel({ ...p, source: source() });
  lireEtat().publies.set(r.id, { le: new Date().toISOString(), par: DEMO_COMPTE.email });
  return r;
}

export async function publicationsOrg(): Promise<Publication[]> {
  const e = lireEtat();
  return demoPublies(source())
    .map((p) => {
      const pub = e.publies.get(p.id);
      return { ...p, publie_le: pub?.le ?? p.created_at, par: pub?.par ?? "service.technique@exemple.nc" };
    })
    .sort((a, b) => b.publie_le.localeCompare(a.publie_le));
}

export async function terminerPublication(reportId: string): Promise<void> {
  demoTerminerOfficiel(reportId);
}

export async function annoncesOrg(): Promise<AnnoncesOrg> {
  const now = Date.now();
  const liste: AnnonceOrg[] = (modele().commune_code ? annoncesPro() : []).map((a) => ({
    id: a.id,
    niveau: a.niveau,
    texte: a.texte,
    source: a.source,
    created_at: new Date(a.createdAt).toISOString(),
    expires_at: new Date(a.expiresAt).toISOString(),
    retiree_at: a.retireeAt ? new Date(a.retireeAt).toISOString() : null,
    actif: a.retireeAt === null && a.expiresAt > now,
    notifier: a.notifier,
    envoyee: a.notifier,
    par: null,
  }));
  const jour = liste.filter((a) => now - new Date(a.created_at).getTime() < 24 * 60 * MIN);
  return {
    annonces: liste,
    publiees_24h: jour.length,
    notifiees_24h: jour.filter((a) => a.notifier).length,
    abonnes: modele().abonnes,
  };
}

export async function publierAnnonce(a: {
  niveau: AnnonceOrg["niveau"];
  texte: string;
  dureeH: number;
  notifier: boolean;
}): Promise<{ id: string; notifiee: boolean }> {
  const id = demoPublierAnnonce({ ...a, texte: a.texte.trim(), source: source() });
  return { id, notifiee: a.notifier };
}

export async function retirerAnnonce(annonceId: string): Promise<void> {
  demoRetirerAnnonce(annonceId);
}

// ---------------------------------------------------------------------
// Lignes d'un transporteur et messages aux voyageurs (démo SMTI seulement,
// prévu pour le pilote : rien de tel n'existe encore dans la vraie base)
// ---------------------------------------------------------------------

export interface MessageVoyageurs {
  id: string;
  ligne: string;
  type: string;
  texte: string;
  envoye_le: string;
  destinataires: number;
}

/** Lignes de l'espace (démo SMTI) ; vide pour les autres espaces. */
export function lignesDemo(orgId: string): LigneDemo[] {
  return orgId === `demo-org-${ORG_DEMO_SMTI.slug}` ? LIGNES_RAI_DEMO : [];
}

export function messagesVoyageurs(): MessageVoyageurs[] {
  return lireEtat().messages;
}

export function envoyerMessageVoyageurs(m: { ligne: LigneDemo; type: string; texte: string }): MessageVoyageurs {
  const msg: MessageVoyageurs = {
    id: `demo-message-${Date.now()}`,
    ligne: m.ligne.nom,
    type: m.type,
    texte: m.texte.trim(),
    envoye_le: new Date().toISOString(),
    destinataires: m.ligne.abonnes,
  };
  lireEtat().messages.unshift(msg);
  return msg;
}
