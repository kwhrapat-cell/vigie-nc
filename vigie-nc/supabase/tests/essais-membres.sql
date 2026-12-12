-- =====================================================================
-- Essais de la LISTE DES MEMBRES (migration 07, étape 2c) : un membre voit
-- les adresses des membres de SON organisation, jamais celles d'une autre.
-- Échec = « Mx échec : … ». À lancer APRÈS schema.sql et les migrations.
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

do $essais_membres$
declare
  a_own uuid := gen_random_uuid();
  a_view uuid := gen_random_uuid();
  b_own uuid := gen_random_uuid();
  x_user uuid := gen_random_uuid();
  v_anon uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_n int;
  v_txt text;
begin
  insert into auth.users (id, is_anonymous, email) values
    (a_own, false, 'M.Own@Essai.NC'), (a_view, false, 'm.view@essai.nc'),
    (b_own, false, 'm.b@essai.nc'), (x_user, false, 'm.x@essai.nc'), (v_anon, true, null);
  insert into organizations (id, slug, nom, created_by) values
    (v_a, 'membres-essai-' || substr(v_a::text, 1, 8), 'Membres A', a_own),
    (v_b, 'membres-essai-' || substr(v_b::text, 1, 8), 'Membres B', b_own);
  insert into memberships (organization_id, user_id, role) values
    (v_a, a_own, 'owner'), (v_a, a_view, 'viewer'), (v_b, b_own, 'owner');

  -- Abonnement en cours (migration 15 : sans abonnement, lecture seule).
  insert into subscriptions (organization_id) values (v_a), (v_b) on conflict do nothing;

  -- M1 : un membre (même lecteur) voit les membres de son organisation.
  perform pg_temp.etre(a_view);
  select count(*), string_agg(email || ':' || role || ':' || est_moi, ',' order by email)
    into v_n, v_txt from org_membres(v_a);
  if v_n <> 2 or v_txt <> 'm.own@essai.nc:owner:false,m.view@essai.nc:viewer:true' then
    raise exception 'M1 échec : liste inattendue (%)', v_txt;
  end if;

  -- M2 : jamais les membres d'une autre organisation.
  begin
    perform 1 from org_membres(v_b);
    raise exception 'M2 échec : un membre de A lit les membres de B';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'M% échec%' then sqlerrm else 'M2 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(x_user);
  begin
    perform 1 from org_membres(v_a);
    raise exception 'M2 échec : un compte sans organisation lit les membres';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'M% échec%' then sqlerrm else 'M2 échec : ' || sqlerrm end; end if;
  end;

  -- M3 : session anonyme et rôle anon : rien.
  perform pg_temp.etre(v_anon);
  begin
    perform 1 from org_membres(v_a);
    raise exception 'M3 échec : une session anonyme lit les membres';
  exception when others then
    if sqlerrm not like '%compte_requis%' then raise exception '%', case when sqlerrm like 'M% échec%' then sqlerrm else 'M3 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();
  execute 'set local role anon';
  begin
    perform 1 from org_membres(v_a);
    raise exception 'M3 échec : anon peut appeler org_membres';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();

  -- M4 : organisation suspendue : liste lisible ; supprimée : refusée.
  update organizations set statut = 'suspendu' where id = v_a;
  perform pg_temp.etre(a_own);
  select count(*) into v_n from org_membres(v_a);
  if v_n <> 2 then raise exception 'M4 échec : membres illisibles quand l''organisation est suspendue'; end if;
  perform pg_temp.admin_base();
  update organizations set statut = 'supprimee' where id = v_a;
  perform pg_temp.etre(a_own);
  begin
    perform 1 from org_membres(v_a);
    raise exception 'M4 échec : membres lisibles dans une organisation supprimée';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'M% échec%' then sqlerrm else 'M4 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();

  raise notice 'ESSAIS MEMBRES OK (4)';
end
$essais_membres$;
