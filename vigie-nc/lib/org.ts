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
  for (const c of ["acces_refuse", "compte_requis", "creation_reservee", "trop_de_creations"]) {
    if (message.includes(c)) return c;
  }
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
  return MESSAGES[codeErreurOrg(err)] ?? repli;
}
