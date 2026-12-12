-- =====================================================================
-- Essais de L'ABONNEMENT QUI COMPTE (migration 15) : essai de 30 jours,
-- délai de grâce, lecture seule quand l'abonnement est terminé, ce qui
-- reste possible (terminer, retirer, supprimer), activation à la main.
-- Échec = « Bx échec : … ».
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
-- L'action doit être refusée avec « abonnement_inactif ».
create or replace function pg_temp.refuse(p_sql text, p_essai text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if sqlerrm like '%abonnement_inactif%' then return; end if;
    raise exception '% échec : mauvaise erreur (%)', p_essai, sqlerrm;
  end;
  raise exception '% échec : action acceptée sans abonnement', p_essai;
end $$;

do $essais_abonnement$
declare
  a_own uuid := gen_random_uuid();
  a_op uuid := gen_random_uuid();
  x_user uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
  v_commune text;
  v_dedans geometry;
  lat_in double precision;
  lng_in double precision;
  v_r jsonb;
  v_pub uuid;
  v_ann uuid;
  v_sig uuid;
  v_n int;
  v_fin timestamptz;
  v_etat record;
  v_jeton text;
begin
  -- B1 : règles de date (sans base).
  if org_abonnement_acces('actif', null) <> 'infinity'
     or org_abonnement_acces('pilote', null) <> 'infinity'
     or org_abonnement_acces('essai', null) <> '-infinity'
     or org_abonnement_acces('impaye', null) <> '-infinity'
     or org_abonnement_acces('annule', null) <> '-infinity'
     or org_abonnement_acces('essai', '2027-01-01Z') <> '2027-01-01Z'
     or org_abonnement_acces('annule', '2027-01-01Z') <> '2027-01-01Z'
     or org_abonnement_acces('actif', '2027-01-01Z') <> '2027-01-16Z'
     or org_abonnement_acces('impaye', '2027-01-01Z') <> '2027-01-16Z'
     or org_abonnement_acces('inconnu', '2027-01-01Z') <> '-infinity' then
    raise exception 'B1 échec : règles de date';
  end if;

  -- Une commune libre et un point dedans.
  select c.code, st_pointonsurface(c.geom) into v_commune, v_dedans
    from communes_nc c
   where not exists (select 1 from organizations o where o.commune_code = c.code and o.statut = 'actif')
   order by c.code desc limit 1;
  if v_commune is null then raise exception 'B0 échec : commune libre manquante'; end if;
  lat_in := st_y(v_dedans); lng_in := st_x(v_dedans);

  insert into auth.users (id, is_anonymous, email) values
    (a_own, false, 'b.own@abonnement.nc'), (a_op, false, 'b.op@abonnement.nc'),
    (x_user, false, 'b.x@abonnement.nc');
  insert into organizations (id, slug, nom, categorie, commune_code, created_by) values
    (v_a, 'abonnement-essai-' || substr(v_a::text, 1, 8), 'Mairie essai abonnement', 'commune', v_commune, a_own);
  insert into memberships (organization_id, user_id, role) values
    (v_a, a_own, 'owner'), (v_a, a_op, 'operator');

  -- B2 : sans abonnement, rien ne s'écrit depuis l'appli.
  perform pg_temp.etre(a_op);
  perform pg_temp.refuse(format(
    'insert into org_signalements (organization_id, type, lat, lng) values (%L, ''travaux'', %s, %s)',
    v_a, lat_in, lng_in), 'B2');
  perform pg_temp.admin_base();

  -- B3 : l'essai reçoit 30 jours tout seul, et tout marche pendant l'essai.
  insert into subscriptions (organization_id) values (v_a);
  select periode_fin into v_fin from subscriptions where organization_id = v_a;
  if v_fin is null or v_fin < now() + interval '29 days' or v_fin > now() + interval '31 days' then
    raise exception 'B3 échec : essai sans 30 jours (%)', v_fin;
  end if;
  perform pg_temp.etre(a_op);
  insert into org_signalements (organization_id, type, lat, lng)
  values (v_a, 'travaux', lat_in, lng_in) returning id into v_sig;
  v_r := org_publier_officiel(v_a, 'autre', lat_in, lng_in, 'Rue de l''abonnement', null, 6, null, false);
  v_pub := (v_r->>'id')::uuid;
  v_r := org_annonce_publier(v_a, 'info', 'Essai de l''abonnement : annonce de test', 6, false);
  v_ann := (v_r->>'id')::uuid;
  select * into v_etat from org_abonnement_etat(v_a);
  if v_etat.statut <> 'essai' or not v_etat.valide or v_etat.acces_jusqu_au is null then
    raise exception 'B3 échec : état vu par l''opérateur (%)', v_etat;
  end if;
  -- Une invitation envoyée pendant l'essai (acceptée plus tard, en B4).
  perform pg_temp.etre(a_own);
  v_jeton := org_inviter(v_a, 'b.x@abonnement.nc', 'viewer');
  -- Un non-membre ne voit rien.
  perform pg_temp.etre(x_user);
  select count(*) into v_n from org_abonnement_etat(v_a);
  if v_n <> 0 then raise exception 'B3 échec : état visible d''un non-membre'; end if;
  perform pg_temp.admin_base();

  -- B4 : essai terminé = lecture seule.
  update subscriptions set periode_fin = now() - interval '1 minute' where organization_id = v_a;
  perform pg_temp.etre(a_op);
  perform pg_temp.refuse(format(
    'insert into org_signalements (organization_id, type, lat, lng) values (%L, ''travaux'', %s, %s)',
    v_a, lat_in, lng_in), 'B4 créer');
  perform pg_temp.refuse(format(
    'update org_signalements set statut = ''en_cours'' where id = %L', v_sig), 'B4 modifier');
  perform pg_temp.refuse(format(
    'select org_publier_officiel(%L, ''autre'', %s, %s, ''Rue fermée'', null, 6, null, false)',
    v_a, lat_in, lng_in), 'B4 publier');
  perform pg_temp.refuse(format(
    'select org_annonce_publier(%L, ''info'', ''Annonce refusée sans abonnement'', 6, false)', v_a),
    'B4 annonce');
  select * into v_etat from org_abonnement_etat(v_a);
  if v_etat.valide then raise exception 'B4 échec : état encore valide'; end if;
  perform pg_temp.etre(a_own);
  perform pg_temp.refuse(format(
    'select org_inviter(%L, ''nouveau@abonnement.nc'', ''viewer'')', v_a), 'B4 inviter');
  perform pg_temp.admin_base();
  -- Rien n'a été publié pendant le refus.
  select count(*) into v_n from org_publications where organization_id = v_a and action = 'publier';
  if v_n <> 1 then raise exception 'B4 échec : publication refusée mais enregistrée (%)', v_n; end if;
  -- Un nouveau membre ne peut pas entrer (invitation envoyée pendant l'essai).
  perform pg_temp.etre(x_user);
  perform pg_temp.refuse(format('select org_accepter_invitation(%L)', v_jeton), 'B4 membre');
  perform pg_temp.admin_base();

  -- B5 : ce qui reste possible en lecture seule : terminer, retirer,
  -- supprimer, lire.
  perform pg_temp.etre(a_op);
  perform org_terminer_publication(v_a, v_pub);
  perform org_annonce_retirer(v_a, v_ann);
  select count(*) into v_n from org_signalements where organization_id = v_a;
  if v_n <> 1 then raise exception 'B5 échec : lecture refusée'; end if;
  delete from org_signalements where id = v_sig;
  perform pg_temp.admin_base();
  if exists (select 1 from org_signalements where id = v_sig)
     or (select resolved_at from reports where id = v_pub) is null then
    raise exception 'B5 échec : terminer ou supprimer refusé';
  end if;
  -- L'éditeur SQL (sans session) n'est pas bloqué.
  insert into org_signalements (organization_id, type, lat, lng)
  values (v_a, 'travaux', lat_in, lng_in) returning id into v_sig;

  -- B6 : impayé = délai de grâce de 15 jours, puis lecture seule.
  update subscriptions set statut = 'impaye', periode_fin = now() - interval '5 days' where organization_id = v_a;
  perform pg_temp.etre(a_op);
  update org_signalements set statut = 'en_cours' where id = v_sig;
  perform pg_temp.admin_base();
  update subscriptions set periode_fin = now() - interval '16 days' where organization_id = v_a;
  perform pg_temp.etre(a_op);
  perform pg_temp.refuse(format(
    'update org_signalements set statut = ''ouvert'' where id = %L', v_sig), 'B6');
  perform pg_temp.admin_base();

  -- B7 : activation à la main, à réception du paiement.
  perform vigie_abonnement_activer('abonnement-essai-' || substr(v_a::text, 1, 8), 'pro', (now() + interval '1 year')::date);
  if not org_abonnement_valide(v_a)
     or (select statut from subscriptions where organization_id = v_a) <> 'actif'
     or (select plan from subscriptions where organization_id = v_a) <> 'pro' then
    raise exception 'B7 échec : activation';
  end if;
  perform pg_temp.etre(a_op);
  update org_signalements set statut = 'ouvert' where id = v_sig;
  perform pg_temp.admin_base();
  perform vigie_abonnement_activer('abonnement-essai-' || substr(v_a::text, 1, 8), 'pro', null, 'pilote');
  if (select periode_fin from subscriptions where organization_id = v_a) is not null
     or not org_abonnement_valide(v_a) then
    raise exception 'B7 échec : pilote sans limite';
  end if;
  begin
    perform vigie_abonnement_activer('abonnement-essai-' || substr(v_a::text, 1, 8), 'pro', null, 'annule');
    raise exception 'B7 échec : annulation sans date acceptée';
  exception when others then
    if sqlerrm not like '%date_requise%' then raise exception '%', sqlerrm; end if;
  end;
  -- Chaque changement est noté.
  select count(*) into v_n from org_abonnements_journal where organization_id = v_a;
  if v_n < 6 then raise exception 'B7 échec : journal incomplet (%)', v_n; end if;

  -- B8 : ni l'activation, ni le journal, ni l'abonnement ne s'écrivent depuis l'appli.
  perform pg_temp.etre(a_own);
  begin
    perform vigie_abonnement_activer('abonnement-essai-' || substr(v_a::text, 1, 8), 'entreprise', null);
    raise exception 'B8 échec : activation depuis l''appli';
  exception when insufficient_privilege then null;
  end;
  begin
    perform count(*) from org_abonnements_journal;
    raise exception 'B8 échec : journal lisible';
  exception when insufficient_privilege then null;
  end;
  begin
    update subscriptions set statut = 'actif', periode_fin = null where organization_id = v_a;
    raise exception 'B8 échec : abonnement modifiable';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();

  delete from organizations where id = v_a;
  delete from auth.users where id in (a_own, a_op, x_user);
  delete from org_abonnements_journal where organization_id = v_a;

  raise notice 'ESSAIS ABONNEMENT OK (8)';
end
$essais_abonnement$;
