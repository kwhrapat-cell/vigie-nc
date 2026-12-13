-- =====================================================================
-- Essais de L'IA QUI TROUVE LE LIEU D'UNE PHOTO (migration 16) :
-- qui peut demander, abonnement, interrupteur, limites.
-- Échec = « Lx échec : … ».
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
-- L'appel doit être refusé avec l'erreur attendue.
create or replace function pg_temp.refuse(p_org uuid, p_erreur text, p_essai text)
returns void language plpgsql as $$
begin
  begin
    perform org_ia_lieu_autoriser(p_org);
  exception when others then
    if sqlerrm like '%' || p_erreur || '%' then return; end if;
    raise exception '% échec : mauvaise erreur (%)', p_essai, sqlerrm;
  end;
  raise exception '% échec : appel accepté', p_essai;
end $$;

do $essais_ia_lieu$
declare
  u_own uuid := gen_random_uuid();
  u_op uuid := gen_random_uuid();
  u_vue uuid := gen_random_uuid();
  u_x uuid := gen_random_uuid();
  u_anon uuid := gen_random_uuid();
  v_org uuid := gen_random_uuid();
  v_n int;
begin
  delete from vigie_config where cle in ('ia_photo', 'ia_resume');
  insert into auth.users (id, is_anonymous, email) values
    (u_own, false, 'l.own@ia-lieu.nc'), (u_op, false, 'l.op@ia-lieu.nc'),
    (u_vue, false, 'l.vue@ia-lieu.nc'), (u_x, false, 'l.x@ia-lieu.nc'),
    (u_anon, true, null);
  insert into organizations (id, slug, nom, categorie, created_by) values
    (v_org, 'ia-lieu-essai-' || substr(v_org::text, 1, 8), 'Entreprise essai IA', 'autre', u_own);
  insert into memberships (organization_id, user_id, role) values
    (v_org, u_own, 'owner'), (v_org, u_op, 'operator'), (v_org, u_vue, 'viewer');
  insert into subscriptions (organization_id) values (v_org);

  -- L1 : une session anonyme (citoyen) ne peut pas.
  perform pg_temp.etre(u_anon);
  perform pg_temp.refuse(v_org, 'compte_requis', 'L1');

  -- L2 : ni un lecteur, ni quelqu'un d'un autre espace.
  perform pg_temp.etre(u_vue);
  perform pg_temp.refuse(v_org, 'acces_refuse', 'L2 lecteur');
  perform pg_temp.etre(u_x);
  perform pg_temp.refuse(v_org, 'acces_refuse', 'L2 autre');

  -- L3 : un opérateur pendant l'essai, oui ; l'appel est noté.
  perform pg_temp.etre(u_op);
  perform org_ia_lieu_autoriser(v_org);
  perform pg_temp.etre(u_own);
  perform org_ia_lieu_autoriser(v_org);
  perform pg_temp.admin_base();
  select count(*) into v_n from org_ia_appels where organization_id = v_org;
  if v_n <> 2 then raise exception 'L3 échec : % appels notés', v_n; end if;

  -- L4 : 10 par heure et par personne.
  insert into org_ia_appels (organization_id, user_id)
    select v_org, u_op from generate_series(1, 9);
  perform pg_temp.etre(u_op);
  perform pg_temp.refuse(v_org, 'lieu_ia_heure', 'L4');
  -- L5 : 40 par 24 h et par espace (le propriétaire est bloqué aussi).
  perform pg_temp.admin_base();
  insert into org_ia_appels (organization_id, user_id, created_at)
    select v_org, u_x, now() - interval '2 hours' from generate_series(1, 30);
  perform pg_temp.etre(u_own);
  perform pg_temp.refuse(v_org, 'lieu_ia_jour', 'L5');
  perform pg_temp.admin_base();
  delete from org_ia_appels where organization_id = v_org;

  -- L6 : interrupteur de l'IA photo.
  insert into vigie_config (cle, valeur) values ('ia_photo', 'non')
    on conflict (cle) do update set valeur = excluded.valeur;
  perform pg_temp.etre(u_op);
  perform pg_temp.refuse(v_org, 'ia_coupee', 'L6');
  perform pg_temp.admin_base();
  delete from vigie_config where cle = 'ia_photo';

  -- L7 : abonnement terminé = plus d'IA.
  update subscriptions set periode_fin = now() - interval '1 minute' where organization_id = v_org;
  perform pg_temp.etre(u_op);
  perform pg_temp.refuse(v_org, 'abonnement_inactif', 'L7');
  perform pg_temp.admin_base();

  -- L8 : la trace n'est jamais lisible depuis l'appli.
  perform pg_temp.etre(u_own);
  begin
    perform count(*) from org_ia_appels;
    raise exception 'L8 échec : trace lisible';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();
  if has_function_privilege('anon', 'org_ia_lieu_autoriser(uuid)', 'execute') then
    raise exception 'L8 échec : ouverte à anon';
  end if;

  delete from organizations where id = v_org;
  delete from org_abonnements_journal where organization_id = v_org;
  delete from auth.users where id in (u_own, u_op, u_vue, u_x, u_anon);

  raise notice 'ESSAIS IA LIEU OK (8)';
end
$essais_ia_lieu$;
