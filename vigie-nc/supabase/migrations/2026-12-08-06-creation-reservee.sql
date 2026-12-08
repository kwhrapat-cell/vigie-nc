-- =====================================================================
-- Vigie NC Organisations · étape 2a · création RÉSERVÉE (décision de
-- Patrice du 08/12/2026, « 3b ») : pendant la phase pilote, seules les
-- adresses e-mail de la liste org_createurs peuvent créer une
-- organisation. Les autres demandent par le formulaire de contact.
-- Ré-exécutable. Retour arrière : 2026-12-08-06-creation-reservee-annuler.sql
-- (la création redevient ouverte, comme après la migration 05).
-- À lancer APRÈS 05.
-- Ajouter une adresse (dans l'éditeur SQL de Supabase) :
--   insert into org_createurs (email) values ('prenom@exemple.nc');
-- =====================================================================

create table if not exists org_createurs (
  email text primary key check (email = lower(btrim(email)) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  ajoute_le timestamptz not null default now()
);
alter table org_createurs enable row level security;
revoke all on org_createurs from public, anon, authenticated;

-- L'adresse e-mail du compte connecté (jamais celle d'une session anonyme).
create or replace function org_peut_creer()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from auth.users u
      join org_createurs c on c.email = lower(u.email)
     where u.id = auth.uid() and not coalesce(u.is_anonymous, false)
  )
$$;

-- Même fonction que la migration 05, avec le contrôle de la liste en plus.
create or replace function org_creer(p_slug text, p_nom text, p_categorie text default 'autre')
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_org uuid;
begin
  if not org_peut_creer() then
    raise exception 'creation_reservee' using hint = 'Demandez la création de votre espace à l''équipe Vigie NC.';
  end if;
  if (select count(*) from organizations
      where created_by = v_uid and created_at > now() - interval '24 hours') >= 3 then
    raise exception 'trop_de_creations';
  end if;
  insert into organizations (slug, nom, categorie, created_by)
  values (lower(btrim(p_slug)), btrim(p_nom), coalesce(p_categorie, 'autre'), v_uid)
  returning id into v_org;
  insert into memberships (organization_id, user_id, role) values (v_org, v_uid, 'owner');
  insert into subscriptions (organization_id) values (v_org);
  return v_org;
end;
$$;

revoke execute on function org_peut_creer() from public, anon;
grant execute on function org_peut_creer() to authenticated;
revoke execute on function org_creer(text, text, text) from public, anon;
grant execute on function org_creer(text, text, text) to authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-06-creation-reservee')
on conflict (nom) do nothing;
