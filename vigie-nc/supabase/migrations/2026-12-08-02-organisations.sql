-- =====================================================================
-- Vigie NC Organisations — 02 (étape 1a) : les tables de base.
--
-- Ajoute, À CÔTÉ de l'appli publique (rien d'existant n'est modifié) :
--   organizations  une organisation cliente (commune, BTP, média…)
--   memberships    qui en fait partie, avec quel rôle
--   invitations    invitations par e-mail (jeton gardé seulement en empreinte)
--   subscriptions  l'abonnement de l'organisation (Stripe ou facturation manuelle)
-- et le registre vigie_migrations (quelles migrations sont passées).
--
-- Rôles : owner (propriétaire), admin, operator (opérateur), viewer (lecteur).
--
-- Dans cette étape, PERSONNE ne peut lire ni écrire ces tables depuis l'appli
-- (RLS activée, aucune règle d'accès, droits retirés à anon et
-- authenticated). Les règles « un membre ne voit que ses organisations »
-- arrivent à l'étape 1c.
--
-- Ré-exécutable d'un bloc dans l'éditeur SQL de Supabase.
-- Retour arrière : 2026-12-08-02-organisations-annuler.sql
-- =====================================================================

-- Garde-fou : l'ancien système « organisations » doit d'abord être rangé
-- par 2026-12-08-01-ranger-ancien-org.sql (mêmes noms de tables).
do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'organizations'
               and column_name = 'name') then
    raise exception 'ancien_systeme_present'
      using hint = 'Lancer d''abord 2026-12-08-01-ranger-ancien-org.sql.';
  end if;
end $$;

-- Registre des migrations (nom du fichier, date de passage).
create table if not exists vigie_migrations (
  nom text primary key,
  appliquee_le timestamptz not null default now()
);
alter table vigie_migrations enable row level security;
revoke all on vigie_migrations from anon, authenticated;

-- Rôles dans une organisation.
do $$
begin
  create type org_role as enum ('owner', 'admin', 'operator', 'viewer');
exception when duplicate_object then null;
end $$;

-- ---------------------------------------------------------------------
-- Organisations
-- ---------------------------------------------------------------------
create table if not exists organizations (
  id uuid primary key default gen_random_uuid(),
  -- Adresse de l'espace : /org/<slug> (minuscules, chiffres, tirets).
  slug text not null unique,
  nom text not null,
  -- commune, province, btp, transporteur, entreprise, media, autre
  categorie text not null default 'autre',
  statut text not null default 'actif',
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint organizations_slug_format
    check (char_length(slug) between 3 and 40
           and slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  -- Mots réservés pour les pages de l'espace (/org/nouvelle…).
  constraint organizations_slug_reserve
    check (slug not in ('nouvelle', 'creer', 'admin', 'api', 'connexion',
                        'invitation', 'parametres', 'aide')),
  constraint organizations_nom_longueur
    check (char_length(btrim(nom)) between 2 and 100),
  constraint organizations_categorie_valeurs
    check (categorie in ('commune', 'province', 'btp', 'transporteur',
                         'entreprise', 'media', 'autre')),
  -- supprimee : en attente de suppression définitive (étape 6).
  constraint organizations_statut_valeurs
    check (statut in ('actif', 'suspendu', 'supprimee'))
);

-- ---------------------------------------------------------------------
-- Membres
-- ---------------------------------------------------------------------
create table if not exists memberships (
  organization_id uuid not null references organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role org_role not null default 'viewer',
  invited_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (organization_id, user_id)
);
-- « Mes organisations » : recherche par utilisateur.
create index if not exists memberships_user_idx on memberships (user_id);

-- Un compte membre est un VRAI compte (e-mail), jamais une session anonyme
-- de l'appli publique : les citoyens restent anonymes et hors des
-- organisations.
create or replace function org_membre_pas_anonyme()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if exists (select 1 from auth.users u
             where u.id = new.user_id and coalesce(u.is_anonymous, false)) then
    raise exception 'session_anonyme_interdite'
      using hint = 'Un membre d''organisation doit avoir un compte avec e-mail.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_org_membre_pas_anonyme on memberships;
create trigger trg_org_membre_pas_anonyme
  before insert or update of user_id on memberships
  for each row execute function org_membre_pas_anonyme();

-- ---------------------------------------------------------------------
-- Invitations
-- ---------------------------------------------------------------------
create table if not exists invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references organizations(id) on delete cascade,
  email text not null,
  -- On n'invite jamais directement un propriétaire : il est désigné par
  -- transfert, une fois membre.
  role org_role not null default 'viewer',
  -- Empreinte SHA-256 du jeton envoyé par e-mail ; le jeton lui-même
  -- n'est jamais gardé.
  token_hash bytea not null unique,
  invited_by uuid references auth.users(id) on delete set null,
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_at timestamptz,
  accepted_by uuid references auth.users(id) on delete set null,
  revoked_at timestamptz,
  created_at timestamptz not null default now(),
  constraint invitations_email_format
    check (char_length(email) <= 254
           and email = lower(btrim(email))
           and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  constraint invitations_pas_owner check (role <> 'owner'),
  constraint invitations_token_taille check (octet_length(token_hash) = 32),
  constraint invitations_un_seul_etat
    check (accepted_at is null or revoked_at is null)
);
-- Une seule invitation en attente par adresse et par organisation.
create unique index if not exists invitations_en_attente_unique
  on invitations (organization_id, email)
  where accepted_at is null and revoked_at is null;

-- ---------------------------------------------------------------------
-- Abonnements (un par organisation)
-- ---------------------------------------------------------------------
create table if not exists subscriptions (
  organization_id uuid primary key references organizations(id) on delete cascade,
  plan text not null default 'decouverte',
  -- essai, actif, impaye, annule ; « pilote » = pilote payant facturé à la main
  statut text not null default 'essai',
  -- stripe ou manuel (facture envoyée à la main)
  mode_paiement text not null default 'manuel',
  stripe_customer_id text unique,
  stripe_subscription_id text unique,
  periode_fin timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint subscriptions_plan_valeurs
    check (plan in ('decouverte', 'pro', 'entreprise')),
  constraint subscriptions_statut_valeurs
    check (statut in ('essai', 'actif', 'pilote', 'impaye', 'annule')),
  constraint subscriptions_mode_valeurs
    check (mode_paiement in ('stripe', 'manuel')),
  -- Les identifiants Stripe n'existent qu'en mode Stripe.
  constraint subscriptions_stripe_coherent
    check (mode_paiement = 'stripe'
           or (stripe_customer_id is null and stripe_subscription_id is null))
);

-- ---------------------------------------------------------------------
-- Date de dernière modification, tenue par la base.
-- ---------------------------------------------------------------------
create or replace function org_maj_updated_at()
returns trigger
language plpgsql
set search_path = public, extensions
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_organizations_updated_at on organizations;
create trigger trg_organizations_updated_at
  before update on organizations
  for each row execute function org_maj_updated_at();

drop trigger if exists trg_memberships_updated_at on memberships;
create trigger trg_memberships_updated_at
  before update on memberships
  for each row execute function org_maj_updated_at();

drop trigger if exists trg_subscriptions_updated_at on subscriptions;
create trigger trg_subscriptions_updated_at
  before update on subscriptions
  for each row execute function org_maj_updated_at();

-- ---------------------------------------------------------------------
-- Verrouillage : rien n'est accessible depuis l'appli à cette étape.
-- (Supabase donne par défaut tous les droits sur les nouvelles tables à
-- anon et authenticated : on les retire explicitement.)
-- ---------------------------------------------------------------------
alter table organizations enable row level security;
alter table memberships enable row level security;
alter table invitations enable row level security;
alter table subscriptions enable row level security;

revoke all on organizations from anon, authenticated;
revoke all on memberships from anon, authenticated;
revoke all on invitations from anon, authenticated;
revoke all on subscriptions from anon, authenticated;

revoke execute on function org_membre_pas_anonyme() from public, anon, authenticated;
revoke execute on function org_maj_updated_at() from public, anon, authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-02-organisations')
on conflict (nom) do nothing;
