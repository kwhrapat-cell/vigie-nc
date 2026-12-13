-- =====================================================================
-- Essais du RAPPORT DU TERRITOIRE (migration 17) : qui demande, qui lit,
-- formule, limites, chiffres du territoire, enregistrement par le serveur,
-- rapports du lundi. Échec = « Rx échec : … ».
-- À lancer APRÈS schema.sql et les migrations.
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
create or replace function pg_temp.refuse(p_org uuid, p_genre text, p_erreur text, p_essai text)
returns void language plpgsql as $$
begin
  begin
    perform org_rapport_demander(p_org, p_genre);
  exception when others then
    if sqlerrm like '%' || p_erreur || '%' then return; end if;
    raise exception '% échec : mauvaise erreur (%)', p_essai, sqlerrm;
  end;
  raise exception '% échec : demande acceptée', p_essai;
end $$;

do $essais_rapport$
declare
  u_own uuid := gen_random_uuid();
  u_op uuid := gen_random_uuid();
  u_vue uuid := gen_random_uuid();
  u_x uuid := gen_random_uuid();
  u_anon uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_sans uuid := gen_random_uuid();
  v_commune text;
  v_dedans geometry;
  v_dehors geometry;
  lat_in double precision; lng_in double precision;
  v_r jsonb;
  v_id uuid;
  v_n int;
  v_id_n int;
  v_ancien_secret text;
begin
  select valeur into v_ancien_secret from vigie_config where cle = 'notif_secret';
  insert into vigie_config (cle, valeur) values ('notif_secret', 'secret-essai-rapport')
    on conflict (cle) do update set valeur = excluded.valeur;
  delete from vigie_config where cle in ('ia_rapport', 'ia_resume');

  select c.code, st_pointonsurface(c.geom) into v_commune, v_dedans
    from communes_nc c
   where not exists (select 1 from organizations o where o.commune_code = c.code and o.statut = 'actif')
   order by c.code desc limit 1;
  select st_pointonsurface(c.geom) into v_dehors
    from communes_nc c where c.province <> (select province from communes_nc where code = v_commune)
   order by c.code limit 1;
  if v_commune is null or v_dehors is null then raise exception 'R0 échec : communes manquantes'; end if;
  lat_in := st_y(v_dedans); lng_in := st_x(v_dedans);

  insert into auth.users (id, is_anonymous, email) values
    (u_own, false, 'r.own@rapport.nc'), (u_op, false, 'r.op@rapport.nc'),
    (u_vue, false, 'r.vue@rapport.nc'), (u_x, false, 'r.x@rapport.nc'), (u_anon, true, null);
  insert into organizations (id, slug, nom, categorie, commune_code, created_by) values
    (v_org, 'rapport-essai-' || substr(v_org::text, 1, 8), 'Mairie essai rapport', 'commune', v_commune, u_own);
  insert into organizations (id, slug, nom, categorie, created_by) values
    (v_sans, 'rapport-sans-' || substr(v_sans::text, 1, 8), 'Entreprise sans territoire', 'btp', u_x);
  insert into memberships (organization_id, user_id, role) values
    (v_org, u_own, 'owner'), (v_org, u_op, 'operator'), (v_org, u_vue, 'viewer'), (v_sans, u_x, 'owner');
  insert into subscriptions (organization_id) values (v_org), (v_sans) on conflict do nothing;

  -- Le même radier inondé deux jours différents dans la semaine, un danger
  -- en cours, et un signalement hors du territoire.
  insert into reports (type, lat, lng, lieu, created_at, expires_at) values
    ('inondation', lat_in, lng_in, 'Radier essai rapport', now() - interval '3 days', now() - interval '3 days' + interval '4 hours'),
    ('inondation', lat_in + 0.001, lng_in, 'Radier essai rapport', now() - interval '1 day', now() + interval '2 hours'),
    ('accident', st_y(v_dehors), st_x(v_dehors), 'Dehors essai rapport', now() - interval '1 hour', now() + interval '2 hours');

  -- R1 : une session anonyme ne peut ni demander ni lire.
  perform pg_temp.etre(u_anon);
  perform pg_temp.refuse(v_org, 'situation', 'compte_requis', 'R1');

  -- R2 : un lecteur ne demande pas ; quelqu'un d'un autre espace non plus.
  perform pg_temp.etre(u_vue);
  perform pg_temp.refuse(v_org, 'situation', 'acces_refuse', 'R2 lecteur');
  perform pg_temp.etre(u_x);
  perform pg_temp.refuse(v_org, 'situation', 'acces_refuse', 'R2 autre');

  -- R3 : un opérateur pendant l'essai : les chiffres sont ceux du territoire.
  perform pg_temp.etre(u_op);
  v_r := org_rapport_demander(v_org, 'semaine');
  v_id := (v_r ->> 'id')::uuid;
  if v_id is null then raise exception 'R3 échec : pas d''identifiant'; end if;
  if not (v_r -> 'donnees' -> 'repetes' @> '[{"lieu": "Radier essai rapport", "fois": 2}]'::jsonb) then
    raise exception 'R3 échec : endroit répété manquant (%)', v_r -> 'donnees' -> 'repetes';
  end if;
  if not (v_r -> 'donnees' -> 'en_cours' @> '[{"type": "inondation", "lieu": "Radier essai rapport"}]'::jsonb) then
    raise exception 'R3 échec : danger en cours manquant';
  end if;
  if v_r::text like '%Dehors essai rapport%' then
    raise exception 'R3 échec : signalement hors territoire compté';
  end if;
  -- R3b : un deuxième rapport pendant que le premier s'écrit : refusé.
  perform pg_temp.refuse(v_org, 'situation', 'rapport_en_cours', 'R3b');

  -- R4 : le serveur enregistre le texte avec le secret, pas sans.
  perform pg_temp.admin_base();
  begin
    perform org_rapport_enregistrer('mauvais', v_id, '{"resume": "x"}', 'essai');
    raise exception 'R4 échec : mauvais secret accepté';
  exception when others then
    if sqlerrm not like '%secret_invalide%' then raise; end if;
  end;
  if not org_rapport_enregistrer('secret-essai-rapport', v_id, '{"resume": "Semaine calme."}', 'essai') then
    raise exception 'R4 échec : texte non enregistré';
  end if;
  if org_rapport_enregistrer('secret-essai-rapport', v_id, '{"resume": "Deuxième fois."}', 'essai') then
    raise exception 'R4 échec : réécrit un rapport déjà prêt';
  end if;

  -- R5 : tous les membres lisent, pas les autres.
  perform pg_temp.etre(u_vue);
  select count(*) into v_n from org_rapports_liste(v_org) where statut = 'pret' and texte ->> 'resume' = 'Semaine calme.';
  if v_n <> 1 then raise exception 'R5 échec : lecteur ne voit pas le rapport'; end if;
  perform pg_temp.etre(u_x);
  begin
    perform count(*) from org_rapports_liste(v_org);
    raise exception 'R5 échec : un autre espace lit les rapports';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise; end if;
  end;

  -- R6 : formule Essentiel (« decouverte ») payée : pas de rapport ; Pro : oui.
  perform pg_temp.admin_base();
  update subscriptions set statut = 'actif', plan = 'decouverte', periode_fin = now() + interval '30 days'
   where organization_id = v_org;
  perform pg_temp.etre(u_own);
  perform pg_temp.refuse(v_org, 'situation', 'formule_pro_requise', 'R6 essentiel');
  perform pg_temp.admin_base();
  update subscriptions set plan = 'pro' where organization_id = v_org;
  perform pg_temp.etre(u_own);
  v_r := org_rapport_demander(v_org, 'situation');
  perform pg_temp.admin_base();
  perform org_rapport_enregistrer('secret-essai-rapport', (v_r ->> 'id')::uuid, null, 'essai');
  if (select statut from org_rapports where id = (v_r ->> 'id')::uuid) <> 'echec' then
    raise exception 'R6 échec : échec de l''IA non noté';
  end if;

  -- R7 : 10 rapports par 24 h et par espace.
  insert into org_rapports (organization_id, genre, debut, fin, donnees, statut)
    select v_org, 'situation', now(), now(), '{}', 'pret' from generate_series(1, 8);
  perform pg_temp.etre(u_own);
  perform pg_temp.refuse(v_org, 'situation', 'trop_de_rapports', 'R7');
  perform pg_temp.admin_base();
  delete from org_rapports where organization_id = v_org and donnees = '{}';

  -- R8 : interrupteur, espace sans territoire, abonnement terminé.
  insert into vigie_config (cle, valeur) values ('ia_rapport', 'non')
    on conflict (cle) do update set valeur = excluded.valeur;
  perform pg_temp.etre(u_own);
  perform pg_temp.refuse(v_org, 'situation', 'ia_coupee', 'R8 interrupteur');
  perform pg_temp.admin_base();
  delete from vigie_config where cle = 'ia_rapport';
  perform pg_temp.etre(u_x);
  perform pg_temp.refuse(v_sans, 'situation', 'territoire_requis', 'R8 sans territoire');
  perform pg_temp.admin_base();
  update subscriptions set periode_fin = now() - interval '20 days' where organization_id = v_org;
  perform pg_temp.etre(u_own);
  perform pg_temp.refuse(v_org, 'situation', 'abonnement_inactif', 'R8 abonnement');
  perform pg_temp.admin_base();
  update subscriptions set periode_fin = now() + interval '30 days' where organization_id = v_org;

  -- R9 : rapports du lundi : un par espace dû, pas deux fois (3 espaces
  -- par appel : on appelle jusqu'à ce qu'il n'y ait plus rien à faire).
  v_n := 0;
  for i in 1..30 loop
    select count(*) into v_id_n from org_rapports_hebdo_preparer('secret-essai-rapport');
    exit when v_id_n = 0;
  end loop;
  select count(*) into v_n from org_rapports
   where organization_id = v_org and genre = 'semaine' and demande_par is null;
  if v_n <> 1 then raise exception 'R9 échec : % rapport(s) du lundi', v_n; end if;
  select count(*) into v_n from org_rapports_hebdo_preparer('secret-essai-rapport');
  if v_n <> 0 then raise exception 'R9 échec : rapport du lundi en double'; end if;

  -- R10 : rien de lisible ni d'appelable en direct depuis l'appli.
  perform pg_temp.etre(u_own);
  begin
    perform count(*) from org_rapports;
    raise exception 'R10 échec : table lisible';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();
  if has_function_privilege('anon', 'org_rapport_demander(uuid, text)', 'execute')
     or has_function_privilege('authenticated', 'org_rapport_donnees(uuid, timestamptz, timestamptz)', 'execute') then
    raise exception 'R10 échec : fonction ouverte';
  end if;

  delete from reports where lieu in ('Radier essai rapport', 'Dehors essai rapport');
  delete from organizations where id in (v_org, v_sans);
  delete from org_abonnements_journal where organization_id in (v_org, v_sans);
  delete from auth.users where id in (u_own, u_op, u_vue, u_x, u_anon);
  if v_ancien_secret is null then
    delete from vigie_config where cle = 'notif_secret';
  else
    update vigie_config set valeur = v_ancien_secret where cle = 'notif_secret';
  end if;

  raise notice 'ESSAIS RAPPORT OK (10)';
end
$essais_rapport$;
