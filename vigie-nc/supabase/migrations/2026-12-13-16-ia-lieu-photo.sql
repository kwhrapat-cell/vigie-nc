-- =====================================================================
-- Vigie NC Organisations — 16 : L'IA TROUVE LE LIEU D'UNE PHOTO (décision
-- de Patrice du 13/12/2026, espaces payants seulement).
--
-- Dans « Rue ou lieu » de /org, quand une photo ne contient pas sa
-- position GPS, l'agent peut demander à l'IA de lire ce qu'on voit
-- (panneau de rue, enseigne, nom d'école, numéro de route). L'IA renvoie
-- seulement des noms à chercher ; la position vient toujours
-- d'OpenStreetMap et l'agent choisit. La photo, réduite par le téléphone,
-- n'est gardée nulle part.
--
-- org_ia_lieu_autoriser(p_org) est appelée par le serveur (/api/org/
-- lieu-photo) avec le jeton de l'agent, avant chaque appel à l'IA :
--   - compte avec e-mail (pas une session anonyme)        → compte_requis
--   - propriétaire, admin ou opérateur d'un espace actif   → acces_refuse
--   - abonnement en cours (ou essai)                       → abonnement_inactif
--   - IA allumée (interrupteurs 'ia_resume' et 'ia_photo') → ia_coupee
--   - 10 par heure et par personne                         → lieu_ia_heure
--   - 40 par 24 h et par espace                            → lieu_ia_jour
--   - org_ia_lieu_max_heure() pour toute la base (200 par
--     heure, clé 'ia_lieu_max_heure' de vigie_config)       → ia_quota
-- Trace (espace, personne, heure) effacée après 48 heures.
--
-- Ré-exécutable. Retour arrière : 2026-12-13-16-ia-lieu-photo-annuler.sql
-- À lancer APRÈS 15. Résultat attendu : « Success. No rows returned ».
-- =====================================================================

do $$
begin
  if to_regprocedure('public.org_exiger_abonnement(uuid)') is null
     or to_regprocedure('public.vigie_ia_active()') is null then
    raise exception 'migrations_precedentes_absentes'
      using hint = 'Lancer d''abord schema.sql et les migrations 01 à 15.';
  end if;
end $$;

create table if not exists org_ia_appels (
  id bigint generated always as identity primary key,
  organization_id uuid not null references organizations (id) on delete cascade,
  user_id uuid not null,
  created_at timestamptz not null default now()
);
create index if not exists org_ia_appels_org_idx on org_ia_appels (organization_id, created_at);
create index if not exists org_ia_appels_user_idx on org_ia_appels (user_id, created_at);
alter table org_ia_appels enable row level security;
revoke all on org_ia_appels from public, anon, authenticated;

create or replace function org_ia_lieu_max_heure()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select least(greatest(coalesce(
    (select case when valeur ~ '^[0-9]{1,5}$' then valeur::int end
     from vigie_config where cle = 'ia_lieu_max_heure'),
    200), 1), 10000);
$$;

create or replace function org_ia_lieu_autoriser(p_org uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
begin
  if not org_peut(p_org, array['owner', 'admin', 'operator']::org_role[]) then
    raise exception 'acces_refuse';
  end if;
  perform org_exiger_abonnement(p_org);
  if not vigie_ia_active()
     or coalesce((select valeur from vigie_config where cle = 'ia_photo'), 'oui') = 'non' then
    raise exception 'ia_coupee';
  end if;

  delete from org_ia_appels where created_at < now() - interval '48 hours';

  if (select count(*) from org_ia_appels
      where user_id = v_uid and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'lieu_ia_heure';
  end if;
  if (select count(*) from org_ia_appels
      where organization_id = p_org and created_at > now() - interval '24 hours') >= 40 then
    raise exception 'lieu_ia_jour';
  end if;
  if (select count(*) from org_ia_appels
      where created_at > now() - interval '1 hour') >= org_ia_lieu_max_heure() then
    raise exception 'ia_quota';
  end if;

  insert into org_ia_appels (organization_id, user_id) values (p_org, v_uid);
end;
$$;

revoke execute on function org_ia_lieu_max_heure() from public, anon, authenticated;
revoke execute on function org_ia_lieu_autoriser(uuid) from public, anon;
grant execute on function org_ia_lieu_autoriser(uuid) to authenticated;

insert into vigie_migrations (nom) values ('2026-12-13-16-ia-lieu-photo')
on conflict (nom) do nothing;
