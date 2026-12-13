// Vigie NC Organisations · logique pure de l'espace /org (étape 2a).
// Sans dépendance, testée par tests/org.test.ts.
// ⚠️ Règles alignées sur supabase/migrations/2026-12-08-02-organisations.sql
// (adresse : 3 à 40 caractères, minuscules, chiffres, tirets, mots réservés ;
// nom : 2 à 100 caractères ; catégories) et sur les codes d'erreur des
// migrations 05 et 06.

export type OrgRole = "owner" | "admin" | "operator" | "viewer";
export type OrgCategorie = "commune" | "province" | "btp" | "transporteur" | "entreprise" | "media" | "autre";
export type OrgStatut = "actif" | "suspendu" | "supprimee";

export const SLUG_MIN = 3;
export const SLUG_MAX = 40;
export const NOM_MIN = 2;
export const NOM_MAX = 100;

/** Adresses prises par les pages de l'espace (/org/nouvelle, /org/connexion…). */
export const SLUGS_RESERVES = ["nouvelle", "creer", "admin", "api", "connexion", "invitation", "parametres", "aide"];

export const ROLE_LIBELLES: Record<OrgRole, string> = {
  owner: "Propriétaire",
  admin: "Administrateur",
  operator: "Opérateur",
  viewer: "Lecteur",
};

export const CATEGORIES: { id: OrgCategorie; label: string }[] = [
  { id: "commune", label: "Commune" },
  { id: "province", label: "Province" },
  { id: "btp", label: "BTP, travaux publics" },
  { id: "transporteur", label: "Transporteur" },
  { id: "entreprise", label: "Entreprise" },
  { id: "media", label: "Média" },
  { id: "autre", label: "Autre" },
];

export function libelleCategorie(c: string): string {
  return CATEGORIES.find((x) => x.id === c)?.label ?? "Autre";
}

/** « Ville de Païta » → « ville-de-paita » (proposition, modifiable). */
export function slugDepuisNom(nom: string): string {
  return nom
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, SLUG_MAX)
    .replace(/-+$/g, "");
}

/** Message d'erreur pour l'adresse, ou null si elle est bonne. */
export function erreurSlug(slug: string): string | null {
  const s = slug.trim();
  if (s.length < SLUG_MIN) return `Au moins ${SLUG_MIN} caractères.`;
  if (s.length > SLUG_MAX) return `${SLUG_MAX} caractères au plus.`;
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(s)) {
    return "Minuscules sans accent, chiffres et tirets seulement (pas de tiret au début, à la fin ni deux de suite).";
  }
  if (SLUGS_RESERVES.includes(s)) return "Cette adresse est réservée, choisissez-en une autre.";
  return null;
}

/** Message d'erreur pour le nom, ou null s'il est bon. */
export function erreurNom(nom: string): string | null {
  const n = nom.trim();
  if (n.length < NOM_MIN) return `Au moins ${NOM_MIN} caractères.`;
  if (n.length > NOM_MAX) return `${NOM_MAX} caractères au plus.`;
  return null;
}

/** Adresse e-mail plausible (la vraie vérification : le code reçu). */
export function emailValide(email: string): boolean {
  return /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email.trim());
}

export function normaliserEmail(email: string): string {
  return email.trim().toLowerCase();
}

/** Code reçu par e-mail : seulement les chiffres (espaces et tirets collés ignorés). */
export function normaliserCode(saisie: string): string {
  return saisie.replace(/\D/g, "").slice(0, 8);
}

/** Supabase envoie 6 chiffres par défaut (réglable jusqu'à 8). */
export function codeComplet(code: string): boolean {
  return /^\d{6,8}$/.test(code);
}

/**
 * Où revenir après la connexion. Seulement une page de l'espace /org
 * (jamais une adresse extérieure glissée dans le lien).
 */
export function suiteSure(suite: string | null | undefined): string {
  if (!suite) return "/org";
  if (!/^\/org(\/[A-Za-z0-9\-_/?=&%.]*)?$/.test(suite) || suite.includes("//")) return "/org";
  return suite;
}

const MESSAGES: Record<string, string> = {
  acces_refuse: "Votre rôle ne permet pas cette action.",
  compte_requis: "Connectez-vous avec votre adresse e-mail.",
  creation_reservee:
    "La création d'un espace est réservée pendant la phase pilote. Écrivez à l'équipe Vigie NC pour en demander un.",
  trop_de_creations: "Trop de créations aujourd'hui : réessayez demain.",
  slug_pris: "Cette adresse est déjà prise, choisissez-en une autre.",
  slug_invalide: "Adresse invalide : minuscules sans accent, chiffres et tirets.",
  nom_invalide: `Le nom doit faire entre ${NOM_MIN} et ${NOM_MAX} caractères.`,
  code_invalide: "Code incorrect ou expiré. Vérifiez-le ou demandez-en un nouveau.",
  trop_de_demandes: "Trop de demandes : attendez quelques minutes avant de redemander un code.",
  email_invalide: "Adresse e-mail invalide.",
  reseau: "Pas de connexion : vérifiez le réseau et réessayez.",
  hors_nc: "Le point doit être en Nouvelle-Calédonie.",
  territoire_pris: "Cette commune (ou province) a déjà son espace. Écrivez à l'équipe Vigie NC en cas d'erreur.",
  territoire_inconnu: "Choisissez la commune (ou la province) de l'espace.",
  territoire_inattendu: "Seuls les espaces de commune ou de province ont un territoire.",
  territoire_fixe: "Un espace rattaché à une commune ou une province garde sa catégorie.",
  territoire_requis: "Seuls les espaces de commune ou de province publient sur la carte publique.",
  hors_territoire: "Le point doit être dans votre territoire (commune ou province).",
  trop_de_publications: "Limite atteinte : 50 publications par 24 heures. Réessayez plus tard.",
  lieu_manquant: "Indiquez le lieu (au moins 2 caractères).",
  description_trop_longue: "Description : 200 caractères au plus.",
  chantier_date_invalide: "Date de fin du chantier invalide (au plus 6 mois).",
  chantier_type_invalide: "Une date de fin ne s'utilise que pour des travaux.",
  duree_invalide: "Durée invalide.",
  publication_introuvable: "Ce point n'a pas été publié par votre espace.",
  position_hors_nc: "Le point doit être en Nouvelle-Calédonie.",
  annonce_niveau_invalide: "Choisissez le niveau de l'annonce.",
  annonce_trop_courte: "Le message est trop court (10 caractères au moins).",
  annonce_trop_longue: "Le message est trop long (280 caractères au plus).",
  annonce_duree_invalide: "Durée invalide (1 à 72 heures).",
  annonce_notif_info: "Une simple information n'envoie pas de notification : choisissez Vigilance ou Urgence.",
  trop_d_annonces: "Limite atteinte : 10 annonces par 24 heures. Réessayez plus tard.",
  trop_de_notifications: "Limite atteinte : 3 annonces notifiées par 24 heures. Publiez-la sans notification.",
  annonce_introuvable: "Cette annonce n'a pas été publiée par votre espace.",
  abonnement_inactif:
    "L'abonnement de cet espace est terminé : consultation seulement. Écrivez à l'équipe Vigie NC pour le renouveler.",
  lieu_ia_heure: "Limite atteinte : 10 lectures de photo par l'IA par heure. Tapez la rue, ou touchez la carte.",
  lieu_ia_jour: "Limite de l'espace atteinte pour aujourd'hui (lectures de photo par l'IA). Tapez la rue, ou touchez la carte.",
  ia_quota: "L'IA est très demandée en ce moment : réessayez dans quelques minutes, ou tapez la rue.",
  ia_coupee: "La lecture des photos par l'IA est arrêtée pour le moment. Tapez la rue, ou touchez la carte.",
  ia_non_configuree: "La lecture des photos par l'IA n'est pas disponible. Tapez la rue, ou touchez la carte.",
  ia_indisponible: "L'IA n'a pas pu lire la photo. Réessayez, ou tapez la rue.",
  formule_pro_requise:
    "Le Rapport du territoire fait partie de la formule Pro. Écrivez à l'équipe Vigie NC pour changer de formule.",
  rapport_en_cours: "Un rapport est déjà en cours de rédaction : patientez une minute.",
  trop_de_rapports: "Limite atteinte : 10 rapports par 24 heures. Réessayez plus tard.",
};

/**
 * Code d'erreur lisible à partir d'une erreur Supabase (base ou connexion).
 * Les messages techniques ne sont jamais montrés tels quels.
 */
export function codeErreurOrg(err: unknown): string {
  const e = (err && typeof err === "object" ? err : {}) as {
    message?: unknown;
    code?: unknown;
    status?: unknown;
    name?: unknown;
  };
  const message = typeof e.message === "string" ? e.message : "";
  const code = typeof e.code === "string" ? e.code : "";
  // Les codes plus longs d'abord (« annonce_duree_invalide » contient « duree_invalide »).
  for (const c of [
    "annonce_niveau_invalide",
    "annonce_trop_courte",
    "annonce_trop_longue",
    "annonce_duree_invalide",
    "annonce_notif_info",
    "trop_d_annonces",
    "trop_de_notifications",
    "annonce_introuvable",
    "abonnement_inactif",
    "lieu_ia_heure",
    "lieu_ia_jour",
    "ia_quota",
    "ia_coupee",
    "ia_non_configuree",
    "formule_pro_requise",
    "rapport_en_cours",
    "trop_de_rapports",
    "acces_refuse",
    "compte_requis",
    "creation_reservee",
    "trop_de_creations",
    "dernier_proprietaire",
    "invitation_invalide",
    "role_interdit",
    "trop_d_invitations",
    "territoire_pris",
    "territoire_inconnu",
    "territoire_inattendu",
    "territoire_requis",
    "hors_territoire",
    "trop_de_publications",
    "lieu_manquant",
    "description_trop_longue",
    "chantier_date_invalide",
    "chantier_type_invalide",
    "duree_invalide",
    "publication_introuvable",
    "position_hors_nc",
  ]) {
    if (message.includes(c)) return c;
  }
  // Refus des règles d'accès (RLS) : rôle insuffisant ou organisation suspendue.
  if (code === "42501" || /row-level security|permission denied/i.test(message)) return "acces_refuse";
  if (/org_signalements_en_nc/.test(message)) return "hors_nc";
  if (/organizations_territoire_categorie/.test(message)) return "territoire_fixe";
  if (/organizations_une_par_(commune|province)/.test(message)) return "territoire_pris";
  if (code === "23505" || /organizations_slug_key/.test(message)) return "slug_pris";
  if (/organizations_slug_(format|reserve)/.test(message)) return "slug_invalide";
  if (/organizations_nom_longueur/.test(message)) return "nom_invalide";
  if (code === "otp_expired" || /token has expired|invalid.*(otp|token)/i.test(message)) return "code_invalide";
  if (code === "over_email_send_rate_limit" || e.status === 429 || /rate limit/i.test(message)) {
    return "trop_de_demandes";
  }
  if (code === "email_address_invalid" || /email.*invalid/i.test(message)) return "email_invalide";
  if (/Failed to fetch|NetworkError|Load failed/i.test(message)) return "reseau";
  return "inconnu";
}

export function messageErreurOrg(err: unknown, repli: string): string {
  const code = codeErreurOrg(err);
  return MESSAGES[code] ?? MESSAGES_MEMBRES[code] ?? repli;
}

// ---------------------------------------------------------------------
// Tableau de bord (étape 2b) : rôle affiché, signalements privés, sources
// ⚠️ Droits alignés sur les règles de la base (migration 05) : l'écran ne
// fait que masquer les boutons, la base décide.
// ---------------------------------------------------------------------

/** « Commune — vous êtes propriétaire » (catégorie et rôle sans confusion). */
export function ligneRole(categorie: string, role: OrgRole): string {
  return `${libelleCategorie(categorie)} — vous êtes ${ROLE_LIBELLES[role].toLowerCase()}`;
}

/** Créer et modifier un signalement privé : owner, admin, operator, organisation active. */
export function peutEcrireSignalement(role: OrgRole, statut: OrgStatut): boolean {
  return statut === "actif" && role !== "viewer";
}

/** Supprimer : owner et admin tous ; operator seulement les siens. */
export function peutSupprimerSignalement(role: OrgRole, statut: OrgStatut, estAuteur: boolean): boolean {
  if (statut !== "actif") return false;
  if (role === "owner" || role === "admin") return true;
  return role === "operator" && estAuteur;
}

export type StatutSignalement = "ouvert" | "en_cours" | "resolu";

export const STATUTS_SIGNALEMENT: { id: StatutSignalement; label: string }[] = [
  { id: "ouvert", label: "Ouvert" },
  { id: "en_cours", label: "En cours" },
  { id: "resolu", label: "Résolu" },
];

export function libelleStatut(s: StatutSignalement): string {
  return STATUTS_SIGNALEMENT.find((x) => x.id === s)?.label ?? "Ouvert";
}

/** Champs à écrire pour changer de statut (la base exige resolu_le si et seulement si « resolu »). */
export function champsStatut(s: StatutSignalement, maintenant = new Date()): { statut: StatutSignalement; resolu_le: string | null } {
  return { statut: s, resolu_le: s === "resolu" ? maintenant.toISOString() : null };
}

/** Les trois sources de la carte du tableau de bord. */
export type SourceCarte = "citoyen" | "officiel" | "prive";

export const SOURCES_CARTE: { id: SourceCarte; label: string; aide: string }[] = [
  { id: "citoyen", label: "Citoyens", aide: "Signalements publics de la carte Vigie NC" },
  { id: "officiel", label: "Officiels « Vérifié »", aide: "Points publiés par une commune ou l'équipe" },
  { id: "prive", label: "Privés", aide: "Signalements de votre organisation, visibles de ses membres seulement" },
];

/** Un point public est « officiel » s'il porte une source vérifiée. */
export function sourcePublique(officialSource: string | null | undefined): Exclude<SourceCarte, "prive"> {
  return officialSource && officialSource.trim() ? "officiel" : "citoyen";
}

export const SIG_LIEU_MAX = 120;
export const SIG_DESCRIPTION_MAX = 1000;

export interface BrouillonSignalement {
  type: string | null;
  position: { lat: number; lng: number } | null;
  lieu: string;
  description: string;
}

/** Ce qui manque avant d'enregistrer (null : prêt). Mêmes limites que la table org_signalements. */
export function manqueSignalement(b: BrouillonSignalement): string | null {
  if (!b.type) return "Choisissez le type.";
  if (b.type === "sos") return "Le type SOS n'existe pas pour les signalements privés.";
  if (!b.position) return "Placez le point sur la carte.";
  const { lat, lng } = b.position;
  if (!(lat >= -23.2 && lat <= -19.0 && lng >= 163.0 && lng <= 168.6)) {
    return "Le point doit être en Nouvelle-Calédonie.";
  }
  if (b.lieu.trim().length > SIG_LIEU_MAX) return `Lieu : ${SIG_LIEU_MAX} caractères au plus.`;
  if (b.description.trim().length > SIG_DESCRIPTION_MAX) {
    return `Description : ${SIG_DESCRIPTION_MAX} caractères au plus.`;
  }
  return null;
}

// ---------------------------------------------------------------------
// Membres et invitations (étape 2c) · droits alignés sur org_inviter,
// org_changer_role, org_retirer_membre, org_quitter (migration 05).
// ---------------------------------------------------------------------

export const ROLE_AIDES: Record<OrgRole, string> = {
  owner: "Tous les droits, y compris nommer d'autres propriétaires",
  admin: "Gère les membres, les invitations et les signalements",
  operator: "Crée et suit les signalements privés",
  viewer: "Consulte seulement",
};

/** Inviter, changer un rôle, retirer : owner et admin, organisation active. */
export function peutGererMembres(role: OrgRole, statut: OrgStatut): boolean {
  return statut === "actif" && (role === "owner" || role === "admin");
}

/** Rôles proposés dans une invitation (jamais propriétaire : il se nomme parmi les membres). */
export function rolesInvitables(monRole: OrgRole): OrgRole[] {
  return monRole === "owner" || monRole === "admin" ? ["viewer", "operator", "admin"] : [];
}

/** Rôles que je peux donner à ce membre (vide : je ne peux pas le modifier). */
export function rolesAttribuables(monRole: OrgRole, roleCible: OrgRole): OrgRole[] {
  if (monRole === "owner") return ["viewer", "operator", "admin", "owner"];
  if (monRole === "admin" && roleCible !== "owner") return ["viewer", "operator", "admin"];
  return [];
}

/** Retirer un membre : pas soi-même (« Quitter »), et un admin ne retire jamais un propriétaire. */
export function peutRetirerMembre(monRole: OrgRole, roleCible: OrgRole, estMoi: boolean): boolean {
  if (estMoi) return false;
  if (monRole === "owner") return true;
  return monRole === "admin" && roleCible !== "owner";
}

/** Le jeton d'invitation : 64 caractères hexadécimaux (org_inviter). */
export function jetonValide(jeton: string | null | undefined): jeton is string {
  return typeof jeton === "string" && /^[0-9a-f]{64}$/.test(jeton);
}

export function lienInvitation(origine: string, jeton: string): string {
  return `${origine.replace(/\/+$/, "")}/org/invitation?jeton=${jeton}`;
}

/** Message prêt à envoyer (WhatsApp, SMS, e-mail). */
export function messageInvitation(nomOrg: string, email: string, lien: string): string {
  return (
    `Vous êtes invité(e) à rejoindre « ${nomOrg} » sur Vigie NC Organisations.\n` +
    `Ouvrez ce lien et connectez-vous avec l'adresse ${email} :\n${lien}\n` +
    `Le lien est valable 7 jours et ne sert qu'une fois.`
  );
}

export const MESSAGES_MEMBRES: Record<string, string> = {
  dernier_proprietaire: "Il doit toujours rester au moins un propriétaire. Nommez-en un autre avant.",
  invitation_invalide:
    "Ce lien d'invitation ne marche pas : déjà utilisé, expiré, retiré, ou prévu pour une autre adresse e-mail.",
  role_interdit: "Ce rôle ne peut pas être donné par une invitation.",
  trop_d_invitations: "Trop d'invitations en attente (50 au plus). Retirez-en avant d'en envoyer d'autres.",
};

// ---------------------------------------------------------------------
// Publier sur la carte PUBLIQUE (étape 3a, migration 11) : point
// « Vérifié » au nom de l'espace, dans son territoire. Mêmes règles que
// org_publier_officiel (la base décide ; l'écran ne fait que guider).
// ---------------------------------------------------------------------

/** Propriétaires, admins et opérateurs d'un espace actif rattaché à un territoire. */
export function peutPublier(role: OrgRole, statut: OrgStatut, aTerritoire: boolean): boolean {
  return aTerritoire && statut === "actif" && role !== "viewer";
}

/** Dangers : les habitants dont la zone d'alerte touche le point sont prévenus. */
export const TYPES_ALERTE = ["accident", "route_coupee", "inondation", "feu", "danger", "meteo"] as const;

export function typeAlerte(type: string | null): boolean {
  return (TYPES_ALERTE as readonly string[]).includes(type ?? "");
}

export const DUREES_PUBLICATION: { heures: number; label: string }[] = [
  { heures: 2, label: "2 h" },
  { heures: 6, label: "6 h" },
  { heures: 24, label: "24 h" },
  { heures: 72, label: "3 jours" },
  { heures: 168, label: "7 jours" },
];

export const PUB_LIEU_MAX = 80;
export const PUB_DESCRIPTION_MAX = 200;
/** Chantier : date de fin au plus 183 jours après aujourd'hui (vigie_chantier_jours_max). */
export const CHANTIER_JOURS_MAX = 183;

/** Date du jour à Nouméa (AAAA-MM-JJ), comme vigie_jour_local de la base. */
export function jourNoumea(maintenant = new Date()): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "Pacific/Noumea" }).format(maintenant);
}

/** AAAA-MM-JJ + n jours. */
export function ajouterJours(jour: string, n: number): string {
  const d = new Date(`${jour}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

export interface BrouillonPublication {
  type: string | null;
  position: { lat: number; lng: number } | null;
  dansTerritoire: boolean;
  lieu: string;
  description: string;
  fin: string | null;
}

/** Ce qui manque avant de publier (null : prêt). */
export function manquePublication(b: BrouillonPublication, aujourdhui = jourNoumea()): string | null {
  if (!b.type) return "Choisissez le type.";
  if (b.type === "sos") return "Le type SOS ne se publie pas.";
  if (!b.position) return "Placez le point sur la carte.";
  if (!b.dansTerritoire) return MESSAGES.hors_territoire;
  const lieu = b.lieu.trim();
  if (lieu.length < 2) return MESSAGES.lieu_manquant;
  if (lieu.length > PUB_LIEU_MAX) return `Lieu : ${PUB_LIEU_MAX} caractères au plus.`;
  if (b.description.trim().length > PUB_DESCRIPTION_MAX) return MESSAGES.description_trop_longue;
  if (b.fin) {
    if (b.type !== "travaux") return MESSAGES.chantier_type_invalide;
    if (b.fin < aujourdhui || b.fin > ajouterJours(aujourdhui, CHANTIER_JOURS_MAX)) return MESSAGES.chantier_date_invalide;
  }
  return null;
}

// ---------------------------------------------------------------------
// Annonces de l'espace (migration 13) : bandeau vu par les habitants du
// territoire. Mêmes règles que org_annonce_publier (la base décide).
// ---------------------------------------------------------------------

export const ANNONCE_DUREES: { heures: number; label: string }[] = [
  { heures: 1, label: "1 h" },
  { heures: 3, label: "3 h" },
  { heures: 6, label: "6 h" },
  { heures: 12, label: "12 h" },
  { heures: 24, label: "24 h" },
  { heures: 48, label: "2 jours" },
  { heures: 72, label: "3 jours" },
];

export interface BrouillonAnnonce {
  niveau: "info" | "vigilance" | "urgence" | null;
  texte: string;
  notifier: boolean;
}

/** Ce qui manque avant de publier l'annonce (null : prête). */
export function manqueAnnonce(b: BrouillonAnnonce): string | null {
  if (!b.niveau) return MESSAGES.annonce_niveau_invalide;
  const n = b.texte.trim().length;
  if (n < 10) return MESSAGES.annonce_trop_courte;
  if (n > 280) return MESSAGES.annonce_trop_longue;
  if (b.notifier && b.niveau === "info") return MESSAGES.annonce_notif_info;
  return null;
}

// ---------------------------------------------------------------------
// Abonnement (migration 15) : après la date d'accès, l'espace passe en
// lecture seule. ⚠️ Règles alignées sur org_abonnement_acces() du SQL :
// l'écran ne fait qu'informer et masquer, la base décide.
// ---------------------------------------------------------------------

export type PlanAbonnement = "decouverte" | "pro" | "entreprise";
export type StatutAbonnement = "essai" | "actif" | "pilote" | "impaye" | "annule";

export interface EtatAbonnement {
  plan: PlanAbonnement;
  statut: StatutAbonnement;
  /** Fin de la période payée (ou de l'essai), null = sans date. */
  periode_fin: string | null;
  /** Accès complet jusqu'à… (délai de grâce compris), null = sans limite ou déjà fermé. */
  acces_jusqu_au: string | null;
  valide: boolean;
}

export const ESSAI_JOURS = 30;
export const GRACE_JOURS = 15;
/** Prévenir quand il reste moins de… */
export const ABONNEMENT_RAPPEL_JOURS = 10;

export const PLAN_LIBELLES: Record<PlanAbonnement, string> = {
  decouverte: "Découverte",
  pro: "Pro",
  entreprise: "Entreprise",
};

export const STATUT_ABONNEMENT_LIBELLES: Record<StatutAbonnement, string> = {
  essai: "Essai gratuit",
  actif: "Actif",
  pilote: "Pilote",
  impaye: "Paiement en attente",
  annule: "Résilié",
};

/** Date courte, heure de Nouméa : « 12/01/2027 ». */
export function dateNoumea(iso: string): string {
  return new Intl.DateTimeFormat("fr-FR", {
    timeZone: "Pacific/Noumea",
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
  }).format(new Date(iso));
}

/**
 * Dernier jour inclus d'une période qui se termine à cette heure : une fin
 * à minuit (Nouméa) le 01/01 donne « 31/12 » (vigie_abonnement_activer
 * enregistre minuit après le dernier jour payé).
 */
export function dernierJour(iso: string): string {
  return dateNoumea(new Date(new Date(iso).getTime() - 1000).toISOString());
}

/** Jours entiers restants avant une date (0 si passée). */
export function joursRestants(iso: string, maintenant = new Date()): number {
  return Math.max(0, Math.ceil((new Date(iso).getTime() - maintenant.getTime()) / 86_400_000));
}

/**
 * Bandeau à montrer en haut de l'espace (null = rien à dire) :
 * lecture seule, ou fin proche (essai, impayé, résiliation, période payée).
 */
export function bandeauAbonnement(
  etat: EtatAbonnement | null | undefined,
  maintenant = new Date(),
): { ton: "bloque" | "rappel"; texte: string } | null {
  if (!etat) return null;
  if (!etat.valide) {
    return {
      ton: "bloque",
      texte:
        "Abonnement terminé : l'espace est en consultation seulement. Écrivez à l'équipe Vigie NC pour le renouveler.",
    };
  }
  if (!etat.acces_jusqu_au) return null;
  const jours = joursRestants(etat.acces_jusqu_au, maintenant);
  const date = dernierJour(etat.acces_jusqu_au);
  if (etat.statut === "impaye") {
    return { ton: "rappel", texte: `Paiement en attente : accès complet jusqu'au ${date} inclus.` };
  }
  if (jours > ABONNEMENT_RAPPEL_JOURS) return null;
  const reste = jours <= 1 ? "moins d'un jour" : `${jours} jours`;
  if (etat.statut === "essai") {
    return { ton: "rappel", texte: `Essai gratuit : encore ${reste} (jusqu'au ${date}).` };
  }
  return { ton: "rappel", texte: `Abonnement : encore ${reste} d'accès complet (jusqu'au ${date}).` };
}

/** Ligne de l'onglet Réglages : « Pro · Actif · payé jusqu'au 31/12/2027 ». */
export function ligneAbonnement(etat: EtatAbonnement): string {
  const debut = `${PLAN_LIBELLES[etat.plan] ?? etat.plan} · ${STATUT_ABONNEMENT_LIBELLES[etat.statut] ?? etat.statut}`;
  if (!etat.periode_fin) return etat.valide ? `${debut} · sans date de fin` : debut;
  const date = dernierJour(etat.periode_fin);
  switch (etat.statut) {
    case "essai":
      return `${debut} · jusqu'au ${date}`;
    case "annule":
      return `${debut} · accès jusqu'au ${date}`;
    case "impaye":
      return `${debut} · échéance du ${date}`;
    default:
      return `${debut} · payé jusqu'au ${date}`;
  }
}
