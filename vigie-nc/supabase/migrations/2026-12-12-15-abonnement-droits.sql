-- =====================================================================
-- Vigie NC Organisations — 15 : L'ABONNEMENT COMPTE (décision de Patrice
-- du 12/12/2026 : « L'abonnement ne limite encore aucun droit. Corrige-le »).
--
-- Jusqu'ici, la table subscriptions n'était lue par aucune règle : un
-- espace « impayé » ou « annulé » gardait tous ses droits, et un essai
-- n'avait pas de date de fin. Désormais :
--
--   statut   accès complet jusqu'à…
--   essai    periode_fin (30 jours après la création, posés par la base)
--   actif    sans limite si periode_fin est vide, sinon periode_fin + 15 j
--   pilote   idem (pilote payant facturé à la main)
--   impaye   periode_fin + 15 jours (délai de grâce), puis lecture seule
--   annule   periode_fin (payé jusqu'au bout), puis lecture seule
--
-- Après cette date, l'espace passe en LECTURE SEULE : tout reste visible,
-- mais plus de nouveau point public, d'annonce, de signalement privé
-- (création ou modification), d'invitation ni de nouveau membre.
-- Restent possibles, pour ne jamais laisser une information périmée ni
-- bloquer l'équipe : terminer un point publié, retirer une annonce,
-- supprimer un signalement privé, changer un rôle, retirer un membre,
-- quitter, renommer l'espace.
--
-- Le contrôle est fait par des déclencheurs (même erreur partout :
-- « abonnement_inactif »), seulement pour les actions venant de l'appli
-- (auth.uid() connu) : l'éditeur SQL de Supabase n'est pas bloqué.
--
-- Activer ou prolonger un espace à réception du paiement (éditeur SQL) :
--   select vigie_abonnement_activer('paita', 'pro', '2027-12-31');
--   select vigie_abonnement_activer('paita', 'pro', null, 'pilote');
-- Tout changement d'abonnement est noté dans org_abonnements_journal.
--
-- Les espaces en essai sans date de fin reçoivent 30 jours à partir
-- d'aujourd'hui (personne n'est coupé d'un coup).
--
-- Ré-exécutable. Retour arrière : 2026-12-12-15-abonnement-droits-annuler.sql
-- À lancer APRÈS 14. Résultat attendu : « Success. No rows returned ».
-- =====================================================================

do $$
begin
  if to_regclass('public.org_publications') is null
     or to_regclass('public.org_signalements') is null then
    raise exception 'migrations_precedentes_absentes'
      using hint = 'Lancer d''abord les migrations 01 à 14.';
  end if;
end $$;

-- Durées (en jours), en un seul endroit.
create or replace function org_essai_jours()
returns int language sql immutable set search_path = public, extensions
as $$ select 30 $$;

create or replace function org_grace_jours()
returns int language sql immutable set search_path = public, extensions
as $$ select 15 $$;

-- Jusqu'à quand l'accès complet est-il ouvert ?
--   'infinity'  = sans limite ; '-infinity' = déjà fermé.
create or replace function org_abonnement_acces(p_statut text, p_fin timestamptz)
returns timestamptz
language sql
stable
set search_path = public, extensions
as $$
  select case
    when p_statut in ('actif', 'pilote') then
      coalesce(p_fin + make_interval(days => org_grace_jours()), 'infinity'::timestamptz)
    when p_statut = 'impaye' then
      coalesce(p_fin + make_interval(days => org_grace_jours()), '-infinity'::timestamptz)
    when p_statut in ('essai', 'annule') then
      coalesce(p_fin, '-infinity'::timestamptz)
    else '-infinity'::timestamptz
  end
$$;

-- L'abonnement de l'organisation permet-il d'écrire ? (pas d'abonnement = non)
create or replace function org_abonnement_valide(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select coalesce(
    (select org_abonnement_acces(s.statut, s.periode_fin) > now()
       from subscriptions s where s.organization_id = p_org),
    false)
$$;

-- État de l'abonnement, pour l'écran (tous les membres : un opérateur doit
-- comprendre pourquoi il ne peut plus publier). Rien pour un non-membre.
create or replace function org_abonnement_etat(p_org uuid)
returns table (plan text, statut text, mode_paiement text, periode_fin timestamptz,
               acces_jusqu_au timestamptz, valide boolean)
language sql
stable
security definer
set search_path = public, extensions
as $$
  select s.plan, s.statut, s.mode_paiement, s.periode_fin,
         nullif(nullif(org_abonnement_acces(s.statut, s.periode_fin), 'infinity'::timestamptz),
                '-infinity'::timestamptz),
         org_abonnement_acces(s.statut, s.periode_fin) > now()
    from subscriptions s
   where s.organization_id = p_org
     and org_est_membre(p_org)
$$;

-- ---------------------------------------------------------------------
-- Essai : 30 jours posés par la base à la création de l'abonnement.
-- ---------------------------------------------------------------------
create or replace function org_abonnement_essai_defaut()
returns trigger
language plpgsql
set search_path = public, extensions
as $$
begin
  if new.statut = 'essai' and new.periode_fin is null then
    new.periode_fin := now() + make_interval(days => org_essai_jours());
  end if;
  return new;
end;
$$;

drop trigger if exists trg_org_abonnement_essai_defaut on subscriptions;
create trigger trg_org_abonnement_essai_defaut
  before insert on subscriptions
  for each row execute function org_abonnement_essai_defaut();

-- Les essais déjà ouverts sans date reçoivent 30 jours à partir d'aujourd'hui.
update subscriptions
   set periode_fin = now() + make_interval(days => org_essai_jours())
 where statut = 'essai' and periode_fin is null;

-- ---------------------------------------------------------------------
-- Journal des changements d'abonnement (jamais lisible par l'appli).
-- ---------------------------------------------------------------------
create table if not exists org_abonnements_journal (
  id bigint generated always as identity primary key,
  organization_id uuid not null,
  ancien_plan text,
  ancien_statut text,
  ancienne_fin timestamptz,
  plan text,
  statut text,
  periode_fin timestamptz,
  par text not null default current_user,
  created_at timestamptz not null default now()
);
create index if not exists org_abonnements_journal_org_idx
  on org_abonnements_journal (organization_id, created_at desc);
alter table org_abonnements_journal enable row level security;
revoke all on org_abonnements_journal from public, anon, authenticated;

create or replace function org_abonnement_noter()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if tg_op = 'INSERT' then
    insert into org_abonnements_journal (organization_id, plan, statut, periode_fin)
    values (new.organization_id, new.plan, new.statut, new.periode_fin);
  elsif (old.plan, old.statut, old.periode_fin) is distinct from (new.plan, new.statut, new.periode_fin) then
    insert into org_abonnements_journal (organization_id, ancien_plan, ancien_statut, ancienne_fin,
                                         plan, statut, periode_fin)
    values (new.organization_id, old.plan, old.statut, old.periode_fin,
            new.plan, new.statut, new.periode_fin);
  end if;
  return null;
end;
$$;

drop trigger if exists trg_org_abonnement_noter on subscriptions;
create trigger trg_org_abonnement_noter
  after insert or update on subscriptions
  for each row execute function org_abonnement_noter();

-- ---------------------------------------------------------------------
-- Le contrôle : un seul garde, posé sur les tables écrites par l'appli.
-- ---------------------------------------------------------------------
create or replace function org_exiger_abonnement(p_org uuid)
returns void
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
begin
  -- Éditeur SQL, tâches de la base : pas de session, pas de contrôle.
  if auth.uid() is null then
    return;
  end if;
  if not org_abonnement_valide(p_org) then
    raise exception 'abonnement_inactif'
      using hint = 'L''abonnement de cet espace est terminé : l''espace est en lecture seule.';
  end if;
end;
$$;

-- Signalements privés : création et modification (la suppression reste).
create or replace function org_abonnement_garde_signalement()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform org_exiger_abonnement(new.organization_id);
  return new;
end;
$$;

drop trigger if exists trg_org_abonnement_signalements on org_signalements;
create trigger trg_org_abonnement_signalements
  before insert or update on org_signalements
  for each row execute function org_abonnement_garde_signalement();

-- Points publics et annonces : le journal org_publications est écrit dans
-- la même transaction que la publication ; le refuser annule tout (point,
-- annonce et notification). Terminer et retirer restent possibles.
create or replace function org_abonnement_garde_publication()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if new.action in ('publier', 'annonce_publier') then
    perform org_exiger_abonnement(new.organization_id);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_org_abonnement_publications on org_publications;
create trigger trg_org_abonnement_publications
  before insert on org_publications
  for each row execute function org_abonnement_garde_publication();

-- Invitations : plus de nouvelle invitation.
create or replace function org_abonnement_garde_invitation()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform org_exiger_abonnement(new.organization_id);
  return new;
end;
$$;

drop trigger if exists trg_org_abonnement_invitations on invitations;
create trigger trg_org_abonnement_invitations
  before insert on invitations
  for each row execute function org_abonnement_garde_invitation();

-- Membres : plus de nouveau membre (invitation acceptée). Le propriétaire
-- ajouté à la création de l'espace passe toujours (l'abonnement d'essai
-- est créé juste après lui).
create or replace function org_abonnement_garde_membre()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if new.role <> 'owner' then
    perform org_exiger_abonnement(new.organization_id);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_org_abonnement_membres on memberships;
create trigger trg_org_abonnement_membres
  before insert on memberships
  for each row execute function org_abonnement_garde_membre();

-- ---------------------------------------------------------------------
-- Activer ou prolonger un espace à réception du paiement (éditeur SQL
-- seulement, jamais depuis l'appli).
--   p_jusqu_au : dernier jour payé (heure de Nouméa), null = sans limite.
-- ---------------------------------------------------------------------
create or replace function vigie_abonnement_activer(p_slug text, p_plan text, p_jusqu_au date,
                                                    p_statut text default 'actif')
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_org uuid;
  v_fin timestamptz;
begin
  select id into v_org from organizations where slug = lower(btrim(p_slug));
  if v_org is null then
    raise exception 'organisation_introuvable' using hint = 'Vérifie l''adresse /org/<slug>.';
  end if;
  if p_statut not in ('essai', 'actif', 'pilote', 'impaye', 'annule') then
    raise exception 'statut_invalide';
  end if;
  -- Fin du dernier jour payé, à minuit heure de Nouméa.
  v_fin := case when p_jusqu_au is null then null
                else ((p_jusqu_au + 1)::timestamp at time zone 'Pacific/Noumea') end;
  if p_statut in ('essai', 'annule', 'impaye') and v_fin is null then
    raise exception 'date_requise' using hint = 'Ce statut a besoin d''une date de fin.';
  end if;
  insert into subscriptions (organization_id, plan, statut, mode_paiement, periode_fin)
  values (v_org, p_plan, p_statut, 'manuel', v_fin)
  on conflict (organization_id) do update
    set plan = excluded.plan, statut = excluded.statut, periode_fin = excluded.periode_fin;
  return format('%s : %s %s, accès complet %s', p_slug, p_plan, p_statut,
                coalesce('jusqu''au ' || to_char(org_abonnement_acces(p_statut, v_fin)
                                                   at time zone 'Pacific/Noumea', 'DD/MM/YYYY'),
                         'sans limite'));
end;
$$;

-- ---------------------------------------------------------------------
-- Droits
-- ---------------------------------------------------------------------
revoke execute on function org_essai_jours() from public, anon;
revoke execute on function org_grace_jours() from public, anon;
revoke execute on function org_abonnement_acces(text, timestamptz) from public, anon;
grant execute on function org_essai_jours() to authenticated;
grant execute on function org_grace_jours() to authenticated;
grant execute on function org_abonnement_acces(text, timestamptz) to authenticated;
revoke execute on function org_abonnement_valide(uuid) from public, anon;
grant execute on function org_abonnement_valide(uuid) to authenticated;
revoke execute on function org_abonnement_etat(uuid) from public, anon;
grant execute on function org_abonnement_etat(uuid) to authenticated;
revoke execute on function org_exiger_abonnement(uuid) from public, anon, authenticated;
revoke execute on function org_abonnement_essai_defaut() from public, anon, authenticated;
revoke execute on function org_abonnement_noter() from public, anon, authenticated;
revoke execute on function org_abonnement_garde_signalement() from public, anon, authenticated;
revoke execute on function org_abonnement_garde_publication() from public, anon, authenticated;
revoke execute on function org_abonnement_garde_invitation() from public, anon, authenticated;
revoke execute on function org_abonnement_garde_membre() from public, anon, authenticated;
revoke execute on function vigie_abonnement_activer(text, text, date, text) from public, anon, authenticated;

insert into vigie_migrations (nom) values ('2026-12-12-15-abonnement-droits')
on conflict (nom) do nothing;
