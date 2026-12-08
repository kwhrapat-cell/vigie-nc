-- =====================================================================
-- Essais des signalements privés des organisations (migration 04).
-- À lancer APRÈS schema.sql et les migrations. Chaque essai qui échoue
-- arrête tout avec un message « Sxx échec : … ».
-- Sur le vrai projet : seulement dans une transaction annulée à la fin.
-- =====================================================================
do $essais_sig$
declare
  v_user uuid := gen_random_uuid();
  v_org uuid;
  v_org2 uuid;
  v_sig uuid;
  v_n int;
  v_droit text;
  v_role text;
  v_avant_stats text;
  v_avant_reports bigint;
  v_avant_signal bigint;
  v_avant_envois bigint;
  -- Mont-Dore
  lat0 constant double precision := -22.2700;
  lng0 constant double precision := 166.5800;
begin
  insert into auth.users (id, is_anonymous) values (v_user, false);
  insert into organizations (slug, nom, categorie) values ('btp-sig-essai', 'BTP essai', 'btp')
  returning id into v_org;
  insert into organizations (slug, nom, categorie) values ('mairie-sig-essai', 'Mairie essai', 'commune')
  returning id into v_org2;

  -- S1 : table présente, RLS activée, aucun droit pour l'appli.
  if to_regclass('public.org_signalements') is null then
    raise exception 'S1 échec : table absente';
  end if;
  if not (select relrowsecurity from pg_class where oid = 'public.org_signalements'::regclass) then
    raise exception 'S1 échec : RLS non activée';
  end if;
  -- anon : rien. authenticated : lecture filtrée, suppression filtrée,
  -- création et modification colonne par colonne seulement (étape 1c).
  foreach v_droit in array array['select', 'insert', 'update', 'delete',
                                  'truncate', 'references', 'trigger'] loop
    if has_table_privilege('anon', 'public.org_signalements', v_droit) then
      raise exception 'S1 échec : anon a le droit %', v_droit;
    end if;
    if v_droit not in ('select', 'delete')
       and has_table_privilege('authenticated', 'public.org_signalements', v_droit) then
      raise exception 'S1 échec : authenticated a le droit % sur toute la table', v_droit;
    end if;
  end loop;
  if has_column_privilege('authenticated', 'public.org_signalements', 'organization_id', 'update')
     or has_column_privilege('authenticated', 'public.org_signalements', 'created_by', 'update') then
    raise exception 'S1 échec : organisation ou auteur modifiable';
  end if;
  begin
    set local role authenticated;
    select count(*) into v_n from org_signalements;
    if v_n <> 0 then raise exception 'S1 échec : signalements visibles sans être membre'; end if;
    reset role;
  end;
  begin
    set local role anon;
    insert into org_signalements (organization_id, type, lat, lng)
    values (v_org, 'travaux', lat0, lng0);
    raise exception 'S1 échec : écriture anonyme acceptée';
  exception when insufficient_privilege then null;
  end;

  -- État de l'appli publique AVANT le signalement privé.
  v_avant_stats := statistiques_zone(lat0, lng0, 5000)::text;
  select count(*) into v_avant_reports from reports;
  select count(*) into v_avant_signal from vigie_signal;
  select count(*) into v_avant_envois from push_envois;

  insert into org_signalements (organization_id, type, lat, lng, lieu, description, created_by)
  values (v_org, 'chaussee_degradee', lat0, lng0, 'RP1, Mont-Dore', 'Nid-de-poule voie montante', v_user)
  returning id into v_sig;

  -- S2 : position calculée par la base.
  if (select round(st_y(geom::geometry)::numeric, 4) from org_signalements where id = v_sig) <> -22.2700 then
    raise exception 'S2 échec : position (geom) mal calculée';
  end if;

  -- S3 : INVISIBLE pour l'appli publique et l'appli Android.
  set local role anon;
  select count(*) into v_n from signalements_proches_v3(lat0, lng0, 5000) s where s.id = v_sig;
  if v_n <> 0 then raise exception 'S3 échec : visible sur la carte publique'; end if;
  select count(*) into v_n from signalement_detail_v3(v_sig);
  if v_n <> 0 then raise exception 'S3 échec : fiche publique trouvée'; end if;
  if statistiques_zone(lat0, lng0, 5000)::text <> v_avant_stats then
    raise exception 'S3 échec : compté dans les chiffres publics';
  end if;
  reset role;
  if (select count(*) from reports) <> v_avant_reports then
    raise exception 'S3 échec : copié dans les signalements publics';
  end if;
  if (select count(*) from vigie_signal) <> v_avant_signal then
    raise exception 'S3 échec : annoncé en temps réel à l''appli publique';
  end if;
  if (select count(*) from push_envois) <> v_avant_envois then
    raise exception 'S3 échec : notification publique envoyée';
  end if;

  -- S4 : règles de saisie.
  begin
    insert into org_signalements (organization_id, type, lat, lng) values (v_org, 'sos', lat0, lng0);
    raise exception 'S4 échec : SOS accepté';
  exception when check_violation then null;
  end;
  begin
    insert into org_signalements (organization_id, type, lat, lng) values (v_org, 'accident', 48.85, 2.35);
    raise exception 'S4 échec : position hors Calédonie acceptée';
  exception when check_violation then null;
  end;
  begin
    insert into org_signalements (organization_id, type, lat, lng, statut)
    values (v_org, 'accident', lat0, lng0, 'termine');
    raise exception 'S4 échec : statut inconnu accepté';
  exception when check_violation then null;
  end;
  begin
    insert into org_signalements (organization_id, type, lat, lng, description)
    values (v_org, 'accident', lat0, lng0, repeat('x', 1001));
    raise exception 'S4 échec : description trop longue acceptée';
  exception when check_violation then null;
  end;
  begin
    insert into org_signalements (type, lat, lng) values ('accident', lat0, lng0);
    raise exception 'S4 échec : signalement sans organisation accepté';
  exception when not_null_violation then null;
  end;
  begin
    update org_signalements set statut = 'resolu' where id = v_sig;
    raise exception 'S4 échec : « résolu » sans date accepté';
  exception when check_violation then null;
  end;
  update org_signalements set statut = 'resolu', resolu_le = now() where id = v_sig;
  begin
    update org_signalements set lat = lat + 0.01 where id = v_sig;
    update org_signalements set geom = null where id = v_sig;
    raise exception 'S4 échec : position modifiable à la main';
  exception when generated_always then null;
  end;

  -- S5 : chaque signalement appartient à UNE organisation ; supprimer
  -- l'organisation A efface les siens, pas ceux de B.
  insert into org_signalements (organization_id, type, lat, lng) values (v_org2, 'inondation', lat0, lng0);
  delete from organizations where id = v_org;
  select count(*) into v_n from org_signalements where organization_id = v_org;
  if v_n <> 0 then raise exception 'S5 échec : signalements de A restés'; end if;
  select count(*) into v_n from org_signalements where organization_id = v_org2;
  if v_n <> 1 then raise exception 'S5 échec : signalements de B touchés'; end if;

  -- S6 : supprimer le compte de l'auteur garde le signalement (auteur effacé).
  insert into org_signalements (organization_id, type, lat, lng, created_by)
  values (v_org2, 'travaux', lat0, lng0, v_user) returning id into v_sig;
  delete from auth.users where id = v_user;
  if (select created_by from org_signalements where id = v_sig) is not null then
    raise exception 'S6 échec : auteur gardé après suppression du compte';
  end if;

  delete from organizations where id = v_org2;
  raise notice 'ESSAIS SIGNALEMENTS PRIVÉS OK (6)';
end
$essais_sig$;
