-- =====================================================================
-- Essais de la CRÉATION RÉSERVÉE (migration 06, étape 2a) : seules les
-- adresses de org_createurs créent une organisation ; la liste elle-même
-- n'est ni lisible ni modifiable par l'appli. Échec = « Cx échec : … ».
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

do $essais_creation$
declare
  u_ok uuid := gen_random_uuid();     -- adresse autorisée (écrite en majuscules)
  u_non uuid := gen_random_uuid();    -- compte e-mail NON autorisé
  u_anon uuid := gen_random_uuid();   -- session anonyme de l'appli publique
  v_org uuid;
  v_n int;
  v_jeton text;
  v_suffixe text := substr(md5(random()::text), 1, 8);
begin
  insert into auth.users (id, is_anonymous, email) values
    (u_ok, false, 'Createur.Essai@Essai.NC'), (u_non, false, 'non.autorise@essai.nc'),
    (u_anon, true, null);
  insert into org_createurs (email) values ('createur.essai@essai.nc') on conflict do nothing;

  -- C1 : compte non autorisé : refus, rien de créé.
  perform pg_temp.etre(u_non);
  if org_peut_creer() then raise exception 'C1 échec : org_peut_creer vrai pour un compte non autorisé'; end if;
  begin
    perform org_creer('creation-essai-non', 'Non', 'autre');
    raise exception 'C1 échec : organisation créée par un compte non autorisé';
  exception when others then
    if sqlerrm not like '%creation_reservee%' then raise exception '%', case when sqlerrm like 'C% échec%' then sqlerrm else 'C1 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();
  if exists (select 1 from organizations where slug = 'creation-essai-non') then
    raise exception 'C1 échec : organisation présente malgré le refus';
  end if;

  -- C2 : adresse autorisée (majuscules ignorées) : création, propriétaire.
  perform pg_temp.etre(u_ok);
  if not org_peut_creer() then raise exception 'C2 échec : org_peut_creer faux pour une adresse autorisée'; end if;
  v_org := org_creer('creation-essai-' || v_suffixe, 'Autorisée', 'commune');
  perform pg_temp.admin_base();
  if (select role from memberships where organization_id = v_org and user_id = u_ok) is distinct from 'owner' then
    raise exception 'C2 échec : le créateur n''est pas propriétaire';
  end if;

  -- C3 : session anonyme : jamais (compte_requis), et org_peut_creer faux.
  perform pg_temp.etre(u_anon);
  if org_peut_creer() then raise exception 'C3 échec : org_peut_creer vrai pour une session anonyme'; end if;
  begin
    perform org_creer('creation-essai-anon', 'Anon', 'autre');
    raise exception 'C3 échec : organisation créée par une session anonyme';
  exception when others then
    if sqlerrm not like '%compte_requis%' then raise exception '%', case when sqlerrm like 'C% échec%' then sqlerrm else 'C3 échec : ' || sqlerrm end; end if;
  end;

  -- C4 : la liste n'est ni lisible ni modifiable par l'appli.
  perform pg_temp.etre(u_ok);
  begin
    select count(*) into v_n from org_createurs;
    raise exception 'C4 échec : un compte lit la liste des créateurs';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.etre(u_non);
  begin
    insert into org_createurs (email) values ('non.autorise@essai.nc');
    raise exception 'C4 échec : un compte s''ajoute lui-même à la liste';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();
  execute 'set local role anon';
  begin
    perform org_peut_creer();
    raise exception 'C4 échec : anon peut appeler org_peut_creer';
  exception when insufficient_privilege then null;
  end;
  begin
    select count(*) into v_n from org_createurs;
    raise exception 'C4 échec : anon lit la liste des créateurs';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();

  -- C5 : le reste ne dépend pas de la liste : le propriétaire (autorisé)
  -- invite, et le membre invité (non autorisé) accepte quand même.
  perform pg_temp.etre(u_ok);
  v_jeton := org_inviter(v_org, 'non.autorise@essai.nc', 'operator');
  perform pg_temp.etre(u_non);
  perform org_accepter_invitation(v_jeton);
  perform pg_temp.admin_base();
  if (select role from memberships where organization_id = v_org and user_id = u_non) is distinct from 'operator' then
    raise exception 'C5 échec : le membre invité (non créateur) n''a pas pu rejoindre';
  end if;
  raise notice 'ESSAIS CRÉATION RÉSERVÉE OK (5)';
end
$essais_creation$;
