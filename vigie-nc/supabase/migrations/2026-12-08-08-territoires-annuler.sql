-- =====================================================================
-- Retour arrière de 2026-12-08-08-territoires.sql : retire les territoires
-- (colonnes, table des communes, fonctions) et remet org_creer comme après
-- la migration 06. Lancer d'abord 2026-12-08-09-communes-annuler.sql.
-- Aucune organisation n'est supprimée.
-- =====================================================================

drop function if exists org_territoire(uuid);
drop function if exists org_territoires_libres();
drop function if exists org_creer(text, text, text, text);

-- Même fonction que la migration 06.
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
revoke execute on function org_creer(text, text, text) from public, anon;
grant execute on function org_creer(text, text, text) to authenticated;

drop index if exists organizations_une_par_commune;
drop index if exists organizations_une_par_province;
alter table organizations drop constraint if exists organizations_territoire_categorie;
alter table organizations drop constraint if exists organizations_province_valeurs;
alter table organizations drop column if exists commune_code;
alter table organizations drop column if exists province;
drop function if exists org_nom_province(text);
drop table if exists communes_nc;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-08-territoires';
  end if;
end
$registre$;
