-- =====================================================================
-- Vigie NC Organisations · étape 2d · TERRITOIRES OFFICIELS (décision de
-- Patrice du 08/12/2026) : une mairie a automatiquement les limites de sa
-- commune, sans empiéter sur une autre ; une province, l'ensemble de ses
-- communes.
--   - communes_nc : limites des 33 communes (Gouvernement de la
--     Nouvelle-Calédonie, data.gouv.nc, Licence Ouverte 2.0), remplies par
--     les scripts 2026-12-08-09-communes-1 à 6 ;
--   - organizations.commune_code / province : choisis à la création, jamais
--     modifiables depuis l'appli ; UNE seule organisation active par commune
--     et par province ;
--   - org_creer reçoit le territoire ; org_territoires_libres (liste à la
--     création) ; org_territoire (contour pour la carte, membres seulement).
-- Rien ne change pour les citoyens anonymes ni pour l'appli Android.
-- Ré-exécutable. Retour arrière : 2026-12-08-08-territoires-annuler.sql
-- À lancer APRÈS 07, puis les scripts 09 (parties 1 à 6).
-- Résultat attendu : « Success. No rows returned ».
-- =====================================================================

create table if not exists communes_nc (
  code text primary key check (code ~ '^988(0[1-9]|[12][0-9]|3[0-3])$'),
  nom text not null check (char_length(nom) between 2 and 40),
  province text not null check (province in ('sud', 'nord', 'iles')),
  geom geometry(MultiPolygon, 4326) not null check (st_isvalid(geom)),
  maj_le timestamptz not null default now()
);
create index if not exists communes_nc_geom on communes_nc using gist (geom);
alter table communes_nc enable row level security;
revoke all on communes_nc from public, anon, authenticated;

alter table organizations add column if not exists commune_code text references communes_nc(code);
alter table organizations add column if not exists province text;

alter table organizations drop constraint if exists organizations_province_valeurs;
alter table organizations add constraint organizations_province_valeurs
  check (province is null or province in ('sud', 'nord', 'iles'));
-- Un territoire va avec sa catégorie : changer la catégorie d'une mairie
-- rattachée est refusé.
alter table organizations drop constraint if exists organizations_territoire_categorie;
alter table organizations add constraint organizations_territoire_categorie
  check ((commune_code is null or categorie = 'commune') and (province is null or categorie = 'province'));

create unique index if not exists organizations_une_par_commune
  on organizations (commune_code) where statut = 'actif' and commune_code is not null;
create unique index if not exists organizations_une_par_province
  on organizations (province) where statut = 'actif' and province is not null;

-- Nom affiché d'une province.
create or replace function org_nom_province(p text)
returns text
language sql
immutable
set search_path = public
as $$
  select case p when 'sud' then 'Province Sud' when 'nord' then 'Province Nord'
                when 'iles' then 'Province des Îles Loyauté' end
$$;

-- Même fonction que la migration 06, avec le territoire en plus
-- (obligatoire pour une commune ou une province, interdit sinon).
drop function if exists org_creer(text, text, text);
create or replace function org_creer(p_slug text, p_nom text, p_categorie text default 'autre',
                                     p_territoire text default null)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_categorie text := coalesce(p_categorie, 'autre');
  v_territoire text := nullif(btrim(coalesce(p_territoire, '')), '');
  v_org uuid;
begin
  if not org_peut_creer() then
    raise exception 'creation_reservee' using hint = 'Demandez la création de votre espace à l''équipe Vigie NC.';
  end if;
  if (select count(*) from organizations
      where created_by = v_uid and created_at > now() - interval '24 hours') >= 3 then
    raise exception 'trop_de_creations';
  end if;
  if v_categorie = 'commune' then
    if v_territoire is null or not exists (select 1 from communes_nc where code = v_territoire) then
      raise exception 'territoire_inconnu';
    end if;
    if exists (select 1 from organizations where commune_code = v_territoire and statut = 'actif') then
      raise exception 'territoire_pris';
    end if;
  elsif v_categorie = 'province' then
    if v_territoire is null or v_territoire not in ('sud', 'nord', 'iles') then
      raise exception 'territoire_inconnu';
    end if;
    if exists (select 1 from organizations where province = v_territoire and statut = 'actif') then
      raise exception 'territoire_pris';
    end if;
  elsif v_territoire is not null then
    raise exception 'territoire_inattendu';
  end if;
  begin
    insert into organizations (slug, nom, categorie, created_by, commune_code, province)
    values (lower(btrim(p_slug)), btrim(p_nom), v_categorie, v_uid,
            case when v_categorie = 'commune' then v_territoire end,
            case when v_categorie = 'province' then v_territoire end)
    returning id into v_org;
  exception when unique_violation then
    -- Deux créations en même temps pour le même territoire.
    if exists (select 1 from organizations where slug = lower(btrim(p_slug))) then raise; end if;
    raise exception 'territoire_pris';
  end;
  insert into memberships (organization_id, user_id, role) values (v_org, v_uid, 'owner');
  insert into subscriptions (organization_id) values (v_org);
  return v_org;
end;
$$;

-- Communes et provinces proposées à la création (pris : déjà un espace
-- actif). Réservé aux comptes autorisés à créer.
create or replace function org_territoires_libres()
returns table (genre text, code text, nom text, province text, pris boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform org_compte_requis();
  if not org_peut_creer() then raise exception 'creation_reservee'; end if;
  return query
    select 'province'::text, p.p, org_nom_province(p.p), p.p,
           exists (select 1 from organizations o where o.province = p.p and o.statut = 'actif')
      from unnest(array['sud', 'nord', 'iles']) as p(p)
    union all
    select 'commune'::text, c.code, c.nom, c.province,
           exists (select 1 from organizations o where o.commune_code = c.code and o.statut = 'actif')
      from communes_nc c
    order by 1 desc, 3;
end;
$$;

-- Contour du territoire d'une organisation (membres seulement) ; null si
-- elle n'en a pas. Une province : toutes ses communes.
create or replace function org_territoire(p_org uuid)
returns json
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_commune text;
  v_province text;
begin
  perform org_compte_requis();
  if not org_est_membre(p_org) then raise exception 'acces_refuse'; end if;
  select commune_code, province into v_commune, v_province from organizations where id = p_org;
  if v_commune is not null then
    return (select json_build_object('genre', 'commune', 'code', c.code, 'nom', c.nom,
                                     'geo', st_asgeojson(c.geom, 4)::json)
              from communes_nc c where c.code = v_commune);
  elsif v_province is not null then
    return (select json_build_object('genre', 'province', 'code', v_province, 'nom', org_nom_province(v_province),
                                     'geo', st_asgeojson(st_collect(d.geom), 4)::json)
              from communes_nc c, lateral st_dump(c.geom) d
             where c.province = v_province
            having count(*) > 0);
  end if;
  return null;
end;
$$;

revoke execute on function org_nom_province(text) from public, anon;
grant execute on function org_nom_province(text) to authenticated;
revoke execute on function org_creer(text, text, text, text) from public, anon;
grant execute on function org_creer(text, text, text, text) to authenticated;
revoke execute on function org_territoires_libres() from public, anon;
grant execute on function org_territoires_libres() to authenticated;
revoke execute on function org_territoire(uuid) from public, anon;
grant execute on function org_territoire(uuid) to authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-08-territoires')
on conflict (nom) do nothing;
