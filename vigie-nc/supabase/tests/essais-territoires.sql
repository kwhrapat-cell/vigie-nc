-- =====================================================================
-- Essais des TERRITOIRES (migrations 08 et 09, étape 2d) : limites des
-- 33 communes, une seule organisation active par commune ou province,
-- contour lisible par les seuls membres, territoire jamais modifiable
-- depuis l'appli. Échec = « Tx échec : … ».
-- À lancer APRÈS schema.sql et les migrations (scripts 09 compris).
-- Sur le vrai projet : seulement dans une transaction annulée à la fin.
-- =====================================================================

create or replace function pg_temp.etre(p_user uuid)
returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create or replace function pg_temp.admin_base()
returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
-- Première commune (ou province) sans organisation active.
create or replace function pg_temp.libre(p_genre text)
returns text language sql as $$
  select case when p_genre = 'commune' then
    (select code from communes_nc c where not exists
       (select 1 from organizations o where o.commune_code = c.code and o.statut = 'actif') order by code limit 1)
  else
    (select p from unnest(array['sud', 'nord', 'iles']) p where not exists
       (select 1 from organizations o where o.province = p and o.statut = 'actif') limit 1)
  end
$$;

do $essais_territoires$
declare
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid();
  u_non uuid := gen_random_uuid();
  u_anon uuid := gen_random_uuid();
  s text := substr(md5(random()::text), 1, 6);
  v_commune text;
  v_province text;
  v_org uuid;
  v_prov uuid;
  v_btp uuid;
  v_n int;
  v_attendu int := (select count(*) from communes_nc) + 3;
  v_j json;
begin
  -- T1 : les 33 communes, valides, dans la bonne province, sans
  -- chevauchement notable ; quelques lieux connus dans la bonne commune.
  if (select count(*) from communes_nc) <> 33 then raise exception 'T1 échec : % communes au lieu de 33', (select count(*) from communes_nc); end if;
  if exists (select 1 from communes_nc where not st_isvalid(geom)) then raise exception 'T1 échec : géométrie invalide'; end if;
  if (select string_agg(province || '=' || n, ',' order by province)
        from (select province, count(*) n from communes_nc group by province) x) <> 'iles=3,nord=17,sud=13' then
    raise exception 'T1 échec : répartition par province inattendue';
  end if;
  if (select string_agg(c.code, ',' order by c.code) from communes_nc c, (values
        (-22.1335, 166.3580), (-22.2760, 166.4530), (-20.9190, 167.2640), (-21.5670, 165.4830)) p(lat, lng)
       where st_contains(c.geom, st_setsrid(st_point(p.lng, p.lat), 4326)))
     is distinct from '98803,98814,98818,98821' then
    raise exception 'T1 échec : Païta, Nouméa, Wé ou Bourail mal placés';
  end if;
  if (select coalesce(sum(st_area(st_intersection(a.geom, b.geom)::geography)), 0)
        from communes_nc a join communes_nc b on a.code < b.code and st_intersects(a.geom, b.geom)) > 50000 then
    raise exception 'T1 échec : des communes se chevauchent';
  end if;
  -- L'espace de Païta d'avant l'étape 2d est rattaché à sa commune.
  if exists (select 1 from organizations where slug = 'paita' and categorie = 'commune' and statut = 'actif')
     and not exists (select 1 from organizations where commune_code = '98821' and statut = 'actif') then
    raise exception 'T1 échec : l''espace de Païta n''est pas rattaché à sa commune';
  end if;

  insert into auth.users (id, is_anonymous, email) values
    (u1, false, 't1-' || s || '@essai.nc'), (u2, false, 't2-' || s || '@essai.nc'),
    (u3, false, 't3-' || s || '@essai.nc'), (u_non, false, 'tnon-' || s || '@essai.nc'), (u_anon, true, null);
  insert into org_createurs (email) values
    ('t1-' || s || '@essai.nc'), ('t2-' || s || '@essai.nc'), ('t3-' || s || '@essai.nc');
  v_commune := pg_temp.libre('commune');
  v_province := pg_temp.libre('province');
  if v_commune is null or v_province is null then raise exception 'T2 échec : aucune commune ou province libre pour l''essai'; end if;

  -- T2 : une mairie choisit sa commune ; une seconde est refusée.
  perform pg_temp.etre(u1);
  v_org := org_creer('terr-c-' || s, 'Mairie essai', 'commune', v_commune);
  perform pg_temp.etre(u2);
  begin
    perform org_creer('terr-c2-' || s, 'Mairie bis', 'commune', v_commune);
    raise exception 'T2 échec : deux espaces actifs pour la même commune';
  exception when others then
    if sqlerrm not like '%territoire_pris%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T2 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_creer('terr-c3-' || s, 'Mairie sans commune', 'commune');
    raise exception 'T2 échec : mairie créée sans commune';
  exception when others then
    if sqlerrm not like '%territoire_inconnu%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T2 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_creer('terr-c4-' || s, 'Mairie inconnue', 'commune', '98899');
    raise exception 'T2 échec : commune inconnue acceptée';
  exception when others then
    if sqlerrm not like '%territoire_inconnu%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T2 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_creer('terr-b-' || s, 'Entreprise', 'btp', v_commune);
    raise exception 'T2 échec : territoire accepté pour une entreprise';
  exception when others then
    if sqlerrm not like '%territoire_inattendu%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T2 échec : ' || sqlerrm end; end if;
  end;
  v_btp := org_creer('terr-b-' || s, 'Entreprise', 'btp');
  v_prov := org_creer('terr-p-' || s, 'Province essai', 'province', v_province);
  perform pg_temp.etre(u3);
  begin
    perform org_creer('terr-p2-' || s, 'Province bis', 'province', v_province);
    raise exception 'T2 échec : deux espaces actifs pour la même province';
  exception when others then
    if sqlerrm not like '%territoire_pris%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T2 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();
  if (select commune_code from organizations where id = v_org) is distinct from v_commune
     or (select province from organizations where id = v_prov) is distinct from v_province
     or (select role from memberships where organization_id = v_org and user_id = u1) is distinct from 'owner' then
    raise exception 'T2 échec : territoire ou propriétaire mal enregistré';
  end if;

  -- T3 : liste à la création : comptes autorisés seulement ; la commune
  -- prise apparaît « pris ».
  perform pg_temp.etre(u3);
  select count(*) into v_n from org_territoires_libres();
  if v_n <> v_attendu then raise exception 'T3 échec : % territoires au lieu de %', v_n, v_attendu; end if;
  if not (select pris from org_territoires_libres() where genre = 'commune' and code = v_commune)
     or not (select pris from org_territoires_libres() where genre = 'province' and code = v_province) then
    raise exception 'T3 échec : territoire pris affiché libre';
  end if;
  perform pg_temp.etre(u_non);
  begin
    perform 1 from org_territoires_libres();
    raise exception 'T3 échec : liste lisible sans autorisation de créer';
  exception when others then
    if sqlerrm not like '%creation_reservee%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T3 échec : ' || sqlerrm end; end if;
  end;

  -- T4 : contour : membres seulement ; null sans territoire ; province =
  -- toutes ses communes.
  perform pg_temp.etre(u1);
  v_j := org_territoire(v_org);
  if v_j->>'genre' <> 'commune' or v_j->>'code' <> v_commune or v_j->'geo'->>'type' <> 'MultiPolygon' then
    raise exception 'T4 échec : contour de la commune inattendu (%)', left(v_j::text, 80);
  end if;
  perform pg_temp.etre(u2);
  if org_territoire(v_btp) is not null then raise exception 'T4 échec : contour pour une entreprise'; end if;
  v_j := org_territoire(v_prov);
  perform pg_temp.admin_base();
  if v_j->>'genre' <> 'province' or json_array_length(v_j->'geo'->'coordinates') <>
       (select count(*) from communes_nc c, lateral st_dump(c.geom) where c.province = v_province) then
    raise exception 'T4 échec : contour de la province incomplet';
  end if;
  perform pg_temp.etre(u2);
  begin
    perform org_territoire(v_org);
    raise exception 'T4 échec : un non-membre lit le contour';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T4 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(u_anon);
  begin
    perform org_territoire(v_org);
    raise exception 'T4 échec : une session anonyme lit le contour';
  exception when others then
    if sqlerrm not like '%compte_requis%' then raise exception '%', case when sqlerrm like 'T% échec%' then sqlerrm else 'T4 échec : ' || sqlerrm end; end if;
  end;

  -- T5 : le territoire ne se change pas depuis l'appli, et une mairie
  -- rattachée ne change pas de catégorie.
  perform pg_temp.etre(u1);
  begin
    update organizations set commune_code = '98818' where id = v_org;
    raise exception 'T5 échec : commune modifiable depuis l''appli';
  exception when insufficient_privilege then null;
  end;
  begin
    update organizations set categorie = 'btp' where id = v_org;
    raise exception 'T5 échec : catégorie d''une mairie rattachée modifiable';
  exception when check_violation then null;
  end;
  update organizations set nom = 'Mairie essai renommée' where id = v_org;

  -- T6 : une organisation suspendue libère sa commune.
  perform pg_temp.admin_base();
  update organizations set statut = 'suspendu' where id = v_org;
  perform pg_temp.etre(u2);
  perform org_creer('terr-c5-' || s, 'Nouvelle mairie', 'commune', v_commune);

  -- T7 : rien pour une visite anonyme (rôle anon) : ni table, ni fonctions.
  perform pg_temp.admin_base();
  set local role anon;
  begin
    perform 1 from communes_nc limit 1;
    raise exception 'T7 échec : anon lit communes_nc';
  exception when insufficient_privilege then null;
  end;
  begin
    perform org_territoire(v_org);
    raise exception 'T7 échec : anon appelle org_territoire';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from org_territoires_libres();
    raise exception 'T7 échec : anon appelle org_territoires_libres';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();

  raise notice 'ESSAIS TERRITOIRES OK (7)';
end
$essais_territoires$;
