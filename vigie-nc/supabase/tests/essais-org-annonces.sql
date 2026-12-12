-- =====================================================================
-- Essais des ANNONCES D'UN ESPACE (migrations 12 et 13) : une commune ou
-- une province publie une annonce pour SON territoire ; seulement les bons
-- rôles ; jamais pour une autre organisation ; notification aux seuls
-- abonnés qui touchent le territoire ; les limites de /pro ne bougent pas.
-- Échec = « Ax échec : … ».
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

do $essais_org_annonces$
declare
  a_op uuid := gen_random_uuid();
  a_view uuid := gen_random_uuid();
  b_op uuid := gen_random_uuid();
  p_op uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_commune text;
  v_province text;
  v_libre text;
  v_dedans geometry;
  v_dehors geometry;
  lat_in double precision;
  lng_in double precision;
  lat_out double precision;
  lng_out double precision;
  v_secret text;
  v_r jsonb;
  v_z jsonb;
  v_id uuid;
  v_id2 uuid;
  v_n int;
  v_code text := 'essai-org-annonces-equipe-0123456789';
begin
  -- Une commune sans espace actif, un point dedans, un point dans une
  -- autre province ; une province sans espace actif (s'il en reste une).
  select c.code, c.province, st_pointonsurface(c.geom) into v_commune, v_province, v_dedans
    from communes_nc c
   where not exists (select 1 from organizations o where o.commune_code = c.code and o.statut = 'actif')
   order by c.code desc limit 1;
  select st_pointonsurface(c.geom) into v_dehors
    from communes_nc c where c.province <> v_province order by c.code limit 1;
  if v_commune is null or v_dehors is null then raise exception 'A0 échec : communes manquantes'; end if;
  lat_in := st_y(v_dedans); lng_in := st_x(v_dedans); lat_out := st_y(v_dehors); lng_out := st_x(v_dehors);
  select p into v_libre from (values ('iles'), ('nord'), ('sud')) t(p)
   where not exists (select 1 from organizations o where o.province = t.p and o.statut = 'actif') limit 1;

  insert into auth.users (id, is_anonymous, email) values
    (a_op, false, 'a.op@essai.nc'), (a_view, false, 'a.view@essai.nc'), (b_op, false, 'a.b@essai.nc'),
    (p_op, false, 'a.prov@essai.nc');
  insert into organizations (id, slug, nom, categorie, commune_code, created_by) values
    (v_a, 'annonce-essai-' || substr(v_a::text, 1, 8), 'Mairie essai annonces', 'commune', v_commune, a_op);
  insert into organizations (id, slug, nom, categorie, created_by) values
    (v_b, 'annonce-essai-' || substr(v_b::text, 1, 8), 'Entreprise essai annonces', 'btp', b_op);
  insert into memberships (organization_id, user_id, role) values
    (v_a, a_op, 'operator'), (v_a, a_view, 'viewer'), (v_b, b_op, 'owner');

  -- Abonnement en cours (migration 15 : sans abonnement, lecture seule).
  insert into subscriptions (organization_id) values (v_a), (v_b) on conflict do nothing;

  -- A1 : un opérateur publie : annonce visible de tous avec le nom de
  -- l'espace et le territoire de la commune (cercle qui la contient).
  perform pg_temp.etre(a_op);
  v_r := org_annonce_publier(v_a, 'info', 'Coupure d''eau rue de l''essai demain matin', 6, false);
  v_id := (v_r->>'id')::uuid;
  perform pg_temp.admin_base();
  select x into v_z from jsonb_array_elements(annonces_actives()) x where x->>'id' = v_id::text;
  if v_z is null or v_z->>'source' <> 'Mairie essai annonces'
     or v_z->'zone'->'territoire'->>'genre' <> 'commune' or v_z->'zone'->'territoire'->>'code' <> v_commune
     or (v_z->'zone'->>'rayon_m')::int < 1000
     or st_distance(st_setsrid(st_makepoint((v_z->'zone'->>'lng')::float8, (v_z->'zone'->>'lat')::float8), 4326)::geography,
                    st_setsrid(st_makepoint(lng_in, lat_in), 4326)::geography) > (v_z->'zone'->>'rayon_m')::int then
    raise exception 'A1 échec : annonce publique inattendue (%)', v_z;
  end if;
  perform pg_temp.etre(a_view);
  v_r := org_annonces_liste(v_a);
  if jsonb_array_length(v_r->'annonces') <> 1 or v_r->'annonces'->0->>'par' <> 'a.op@essai.nc'
     or (v_r->>'publiees_24h')::int <> 1 then
    raise exception 'A1 échec : liste de l''espace inattendue (%)', v_r;
  end if;

  -- A2 : un lecteur ne publie pas ; un espace sans territoire non plus ;
  -- un autre espace ne lit pas la liste.
  begin
    perform org_annonce_publier(v_a, 'info', 'Le lecteur essaie de publier', 6, false);
    raise exception 'A2 échec : un lecteur a publié';
  exception when others then
    if sqlerrm <> 'acces_refuse' then raise exception 'A2 échec : %', sqlerrm; end if;
  end;
  perform pg_temp.etre(b_op);
  begin
    perform org_annonce_publier(v_b, 'info', 'Entreprise sans territoire', 6, false);
    raise exception 'A2 échec : une entreprise a publié';
  exception when others then
    if sqlerrm <> 'territoire_requis' then raise exception 'A2 échec : %', sqlerrm; end if;
  end;
  begin
    perform org_annonces_liste(v_a);
    raise exception 'A2 échec : liste lue par un autre espace';
  exception when others then
    if sqlerrm <> 'acces_refuse' then raise exception 'A2 échec : %', sqlerrm; end if;
  end;

  -- A3 : un autre espace ne retire pas l'annonce.
  begin
    perform org_annonce_retirer(v_b, v_id);
    raise exception 'A3 échec : retrait par un autre espace';
  exception when others then
    if sqlerrm not in ('annonce_introuvable', 'acces_refuse') then raise exception 'A3 échec : %', sqlerrm; end if;
  end;

  -- A4 : règles du message (comme /pro).
  perform pg_temp.etre(a_op);
  begin
    perform org_annonce_publier(v_a, 'info', 'Info avec notification', 6, true);
    raise exception 'A4 échec : info notifiée';
  exception when others then
    if sqlerrm <> 'annonce_notif_info' then raise exception 'A4 échec : %', sqlerrm; end if;
  end;
  begin
    perform org_annonce_publier(v_a, 'urgence', 'Durée trop longue pour une annonce', 73, false);
    raise exception 'A4 échec : 73 h acceptées';
  exception when others then
    if sqlerrm <> 'annonce_duree_invalide' then raise exception 'A4 échec : %', sqlerrm; end if;
  end;
  begin
    perform org_annonce_publier(v_a, 'info', 'court', 6, false);
    raise exception 'A4 échec : texte trop court accepté';
  exception when others then
    if sqlerrm <> 'annonce_trop_courte' then raise exception 'A4 échec : %', sqlerrm; end if;
  end;

  -- A5 : notification seulement aux abonnés dont la zone touche la commune.
  perform pg_temp.admin_base();
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_secret is null then
    v_secret := 'secret-essai-annonces-0000000000000000';
    insert into vigie_config (cle, valeur) values ('notif_secret', v_secret);
  end if;
  insert into push_abonnements (endpoint, p256dh, auth, lat, lng, rayon_km) values
    ('https://essai.nc/org-annonce-dedans', 'k', 'a', lat_in, lng_in, 1),
    ('https://essai.nc/org-annonce-dehors', 'k', 'a', lat_out, lng_out, 1);
  perform pg_temp.etre(a_op);
  v_r := org_annonce_publier(v_a, 'vigilance', 'Vigilance : route inondée au radier de l''essai', 3, true);
  v_id2 := (v_r->>'id')::uuid;
  perform pg_temp.admin_base();
  v_r := annonce_destinataires(v_secret, v_id2);
  if not (v_r->'abonnements' @> '[{"endpoint": "https://essai.nc/org-annonce-dedans"}]')
     or v_r->'abonnements' @> '[{"endpoint": "https://essai.nc/org-annonce-dehors"}]'
     or v_r->'annonce'->'zone'->'territoire'->>'code' <> v_commune then
    raise exception 'A5 échec : destinataires inattendus (%)', v_r;
  end if;
  perform pg_temp.etre(a_op);
  if (org_annonces_liste(v_a)->>'abonnes')::int < 1 then
    raise exception 'A5 échec : abonnés de la commune non comptés';
  end if;

  -- A6 : retirer : l'annonce quitte la carte, notée au journal.
  perform org_annonce_retirer(v_a, v_id);
  perform pg_temp.admin_base();
  if annonces_actives() @> jsonb_build_array(jsonb_build_object('id', v_id))
     or (select count(*) from org_publications where annonce_id = v_id and action = 'annonce_retirer' and user_id = a_op) <> 1 then
    raise exception 'A6 échec : retrait mal fait';
  end if;

  -- A7 : 10 annonces par jour et par espace ; elles ne comptent ni dans
  -- les 5 annonces pour toute la Calédonie, ni dans les limites de /pro.
  insert into annonces (niveau, texte, source, expires_at, organization_id, commune_code, zone_lat, zone_lng, zone_rayon_m)
  select 'info', 'Remplissage essai annonces ' || g, 'Mairie essai annonces', now() + interval '1 hour',
         v_a, v_commune, lat_in, lng_in, 30000
    from generate_series(1, 8) g;
  perform pg_temp.etre(a_op);
  begin
    perform org_annonce_publier(v_a, 'info', 'Onzième annonce de la journée', 6, false);
    raise exception 'A7 échec : 11e annonce acceptée';
  exception when others then
    if sqlerrm <> 'trop_d_annonces' then raise exception 'A7 échec : %', sqlerrm; end if;
  end;
  perform pg_temp.admin_base();
  if (select count(*) from jsonb_array_elements(annonces_actives()) x where x->'zone' is null and x->>'source' = 'Mairie essai annonces') <> 0 then
    raise exception 'A7 échec : une annonce d''espace passe pour toute la Calédonie';
  end if;
  insert into moderateurs (nom, code_hash) values ('Équipe essai annonces', vigie_code_moderation(v_code));
  delete from annonces where perimetre_id is null and commune_code is null and province is null
                        and created_at > now() - interval '24 hours';
  v_r := moderation_annonce_publier(v_code, 'info', 'Annonce de l''équipe pour toute la NC', null, 1, false);
  if not (v_r->>'ok')::boolean or (moderation_annonces(v_code)->>'publiees_24h')::int <> 1 then
    raise exception 'A7 échec : limites de /pro touchées (%)', v_r;
  end if;
  delete from moderateurs where nom = 'Équipe essai annonces';

  -- A8 : une province publie pour toute la province.
  if v_libre is not null then
    insert into organizations (id, slug, nom, categorie, province, created_by) values
      (v_p, 'annonce-essai-' || substr(v_p::text, 1, 8), 'Province essai annonces', 'province', v_libre, p_op);
    insert into memberships (organization_id, user_id, role) values (v_p, p_op, 'owner');
    insert into subscriptions (organization_id) values (v_p) on conflict do nothing;
    perform pg_temp.etre(p_op);
    v_r := org_annonce_publier(v_p, 'urgence', 'Alerte cyclonique de niveau 1 sur la province', 12, false);
    perform pg_temp.admin_base();
    select x into v_z from jsonb_array_elements(annonces_actives()) x where x->>'id' = v_r->>'id';
    if v_z->'zone'->'territoire'->>'genre' <> 'province' or v_z->'zone'->'territoire'->>'code' <> v_libre
       or (select commune_code from annonces where id = (v_r->>'id')::uuid) is not null then
      raise exception 'A8 échec : annonce de province inattendue (%)', v_z;
    end if;
  end if;

  perform pg_temp.admin_base();
  delete from push_abonnements where endpoint like 'https://essai.nc/org-annonce-%';
  raise notice 'ESSAIS ANNONCES DES ESPACES OK (8)';
end
$essais_org_annonces$;
