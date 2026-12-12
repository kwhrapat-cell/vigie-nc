-- =====================================================================
-- Essais de la PUBLICATION PAR UN ESPACE (migration 11, étape 3a) : un
-- point « Vérifié » sur la carte publique, seulement dans le territoire,
-- seulement par les bons rôles, jamais pour une autre organisation.
-- Échec = « Px échec : … ». Types « autre » et « travaux » : aucun envoi
-- d'alerte (ce ne sont pas des dangers).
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

do $essais_publier$
declare
  a_op uuid := gen_random_uuid();
  a_view uuid := gen_random_uuid();
  b_op uuid := gen_random_uuid();
  u_anon uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_commune text;
  v_dedans geometry;
  v_dehors geometry;
  lat_in double precision;
  lng_in double precision;
  lat_out double precision;
  lng_out double precision;
  v_r jsonb;
  v_id uuid;
  v_cit uuid;
  v_n int;
begin
  -- Une commune sans espace actif, un point dedans, un point dans une
  -- commune d'une autre province.
  select c.code, st_pointonsurface(c.geom) into v_commune, v_dedans
    from communes_nc c
   where not exists (select 1 from organizations o where o.commune_code = c.code and o.statut = 'actif')
   order by c.code limit 1;
  select st_pointonsurface(c.geom) into v_dehors
    from communes_nc c where c.province <> (select province from communes_nc where code = v_commune)
   order by c.code limit 1;
  if v_commune is null or v_dehors is null then raise exception 'P0 échec : communes manquantes'; end if;
  lat_in := st_y(v_dedans); lng_in := st_x(v_dedans); lat_out := st_y(v_dehors); lng_out := st_x(v_dehors);

  insert into auth.users (id, is_anonymous, email) values
    (a_op, false, 'p.op@essai.nc'), (a_view, false, 'p.view@essai.nc'), (b_op, false, 'p.b@essai.nc'), (u_anon, true, null);
  insert into organizations (id, slug, nom, categorie, commune_code, created_by) values
    (v_a, 'publier-essai-' || substr(v_a::text, 1, 8), 'Mairie essai publication', 'commune', v_commune, a_op);
  insert into organizations (id, slug, nom, categorie, created_by) values
    (v_b, 'publier-essai-' || substr(v_b::text, 1, 8), 'Entreprise essai', 'btp', b_op);
  insert into memberships (organization_id, user_id, role) values
    (v_a, a_op, 'operator'), (v_a, a_view, 'viewer'), (v_b, b_op, 'owner');

  -- Abonnement en cours (migration 15 : sans abonnement, lecture seule).
  insert into subscriptions (organization_id) values (v_a), (v_b) on conflict do nothing;

  -- P1 : un opérateur publie dans sa commune : point public « Vérifié »
  -- au nom de l'espace, noté avec son auteur.
  perform pg_temp.etre(a_op);
  v_r := org_publier_officiel(v_a, 'autre', lat_in, lng_in, 'Rue de l''essai', 'Tranchée', 6, null, true);
  v_id := (v_r->>'id')::uuid;
  perform pg_temp.admin_base();
  if v_r->>'resultat' <> 'cree'
     or (select source_officielle from reports where id = v_id) is distinct from 'Mairie essai publication'
     or (select count(*) from org_publications where organization_id = v_a and report_id = v_id and user_id = a_op) <> 1 then
    raise exception 'P1 échec : publication mal enregistrée (%)', v_r;
  end if;
  perform pg_temp.etre(a_view);
  v_r := org_publications_liste(v_a);
  if jsonb_array_length(v_r) <> 1 or v_r->0->>'par' <> 'p.op@essai.nc' or not (v_r->0->>'actif')::boolean then
    raise exception 'P1 échec : liste inattendue (%)', v_r;
  end if;

  -- P2 : jamais hors du territoire, jamais par un lecteur, jamais sans
  -- territoire.
  perform pg_temp.etre(a_op);
  begin
    perform org_publier_officiel(v_a, 'travaux', lat_out, lng_out, 'Ailleurs');
    raise exception 'P2 échec : publication hors de la commune';
  exception when others then
    if sqlerrm not like '%hors_territoire%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P2 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(a_view);
  begin
    perform org_publier_officiel(v_a, 'travaux', lat_in, lng_in, 'Lecteur');
    raise exception 'P2 échec : un lecteur publie';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P2 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(b_op);
  begin
    perform org_publier_officiel(v_b, 'travaux', lat_in, lng_in, 'Entreprise');
    raise exception 'P2 échec : une entreprise sans territoire publie';
  exception when others then
    if sqlerrm not like '%territoire_requis%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P2 échec : ' || sqlerrm end; end if;
  end;

  -- P3 : une autre organisation ne voit ni ne termine les publications de A.
  begin
    perform org_publications_liste(v_a);
    raise exception 'P3 échec : B lit les publications de A';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P3 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_terminer_publication(v_b, v_id);
    raise exception 'P3 échec : B termine un point de A';
  exception when others then
    if sqlerrm not like '%publication_introuvable%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P3 échec : ' || sqlerrm end; end if;
  end;

  -- P4 : session anonyme : jamais ; rôle anon : aucune fonction.
  perform pg_temp.etre(u_anon);
  begin
    perform org_publier_officiel(v_a, 'travaux', lat_in, lng_in, 'Anonyme');
    raise exception 'P4 échec : publication par une session anonyme';
  exception when others then
    if sqlerrm not like '%compte_requis%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P4 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();
  set local role anon;
  begin
    perform org_publications_liste(v_a);
    raise exception 'P4 échec : anon appelle org_publications_liste';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from org_publications limit 1;
    raise exception 'P4 échec : anon lit org_publications';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();

  -- P5 : un signalement d'habitant tout près devient « Vérifié » (pas de
  -- doublon).
  insert into reports (type, lat, lng, lieu, expires_at)
  values ('travaux', lat_in + 0.001, lng_in, 'Signalé par un habitant', now() + interval '1 day')
  returning id into v_cit;
  perform pg_temp.etre(a_op);
  v_r := org_publier_officiel(v_a, 'travaux', lat_in + 0.0012, lng_in, 'Chantier vérifié');
  perform pg_temp.admin_base();
  if v_r->>'resultat' <> 'verifie_existant' or (v_r->>'id')::uuid = v_id then
    raise exception 'P5 échec : doublon au lieu de vérifier l''existant (%)', v_r;
  end if;

  -- P6 : chantier avec date de fin ; date pour un autre type refusée.
  perform pg_temp.etre(a_op);
  v_r := org_publier_officiel(v_a, 'travaux', lat_in - 0.01, lng_in, 'Chantier long', null, 24, vigie_jour_local() + 10);
  begin
    perform org_publier_officiel(v_a, 'accident', lat_in, lng_in, 'Accident', null, 24, vigie_jour_local() + 1, false);
    raise exception 'P6 échec : date de fin acceptée pour un accident';
  exception when others then
    if sqlerrm not like '%chantier_type_invalide%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P6 échec : ' || sqlerrm end; end if;
  end;

  -- P7 : terminer : le point quitte la carte publique.
  perform org_terminer_publication(v_a, v_id);
  perform pg_temp.admin_base();
  if (select resolved_at from reports where id = v_id) is null then
    raise exception 'P7 échec : point toujours sur la carte';
  end if;

  -- P8 : 50 par 24 h et par espace ; espace suspendu : plus rien.
  insert into org_publications (organization_id, user_id, action)
  select v_a, a_op, 'publier' from generate_series(1, org_publications_max_jour());
  perform pg_temp.etre(a_op);
  begin
    perform org_publier_officiel(v_a, 'travaux', lat_in, lng_in, 'De trop');
    raise exception 'P8 échec : plafond dépassé';
  exception when others then
    if sqlerrm not like '%trop_de_publications%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P8 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();
  update organizations set statut = 'suspendu' where id = v_a;
  perform pg_temp.etre(a_op);
  begin
    perform org_terminer_publication(v_a, (v_r->>'id')::uuid);
    raise exception 'P8 échec : espace suspendu qui termine un point';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'P% échec%' then sqlerrm else 'P8 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();

  raise notice 'ESSAIS PUBLICATION OK (8)';
end
$essais_publier$;
