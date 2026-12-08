-- =====================================================================
-- Essais de Vigie NC Organisations (supabase/migrations/…-organisations-*).
-- À lancer APRÈS schema.sql et les migrations. Chaque essai qui échoue
-- arrête tout avec un message « Oxx échec : … ».
-- Sur le vrai projet : seulement à l'intérieur d'une transaction annulée
-- à la fin (les données d'essai ne doivent pas rester).
-- =====================================================================
do $essais_org$
declare
  v_vrai uuid := gen_random_uuid();      -- compte avec e-mail
  v_vrai2 uuid := gen_random_uuid();     -- autre compte avec e-mail
  v_anonyme uuid := gen_random_uuid();   -- session anonyme de l'appli publique
  v_org uuid;
  v_org2 uuid;
  v_n int;
  v_table text;
  v_role text;
  v_droit text;
  v_fonction text;
begin
  -- Comptes d'essai (sans e-mail réel).
  insert into auth.users (id, is_anonymous) values
    (v_vrai, false), (v_vrai2, false), (v_anonyme, true);

  -- O1 : tables présentes, RLS activée.
  foreach v_table in array array['organizations', 'memberships', 'invitations',
                                  'subscriptions', 'vigie_migrations'] loop
    if to_regclass('public.' || v_table) is null then
      raise exception 'O1 échec : table % absente', v_table;
    end if;
    if not (select relrowsecurity from pg_class where oid = ('public.' || v_table)::regclass) then
      raise exception 'O1 échec : RLS non activée sur %', v_table;
    end if;
  end loop;

  -- O2 : droits de l'appli. anon : rien. authenticated (compte connecté,
  -- ou session anonyme de l'appli publique) : lecture seule, filtrée par
  -- les règles d'accès (étape 1c) ; aucune écriture directe sur ces tables
  -- (seulement nom/catégorie de l'organisation, colonne par colonne).
  foreach v_table in array array['organizations', 'memberships', 'invitations',
                                  'subscriptions', 'vigie_migrations'] loop
    foreach v_droit in array array['select', 'insert', 'update', 'delete',
                                    'truncate', 'references', 'trigger'] loop
      if has_table_privilege('anon', 'public.' || v_table, v_droit) then
        raise exception 'O2 échec : anon a le droit % sur %', v_droit, v_table;
      end if;
      if v_droit <> 'select' or v_table = 'vigie_migrations' then
        if has_table_privilege('authenticated', 'public.' || v_table, v_droit) then
          raise exception 'O2 échec : authenticated a le droit % sur %', v_droit, v_table;
        end if;
      end if;
    end loop;
  end loop;
  if has_column_privilege('authenticated', 'public.organizations', 'statut', 'update')
     or has_column_privilege('authenticated', 'public.organizations', 'slug', 'update') then
    raise exception 'O2 échec : statut ou adresse modifiable directement';
  end if;

  -- O3 : sans être membre, une session de l'appli ne voit rien.
  begin
    set local role authenticated;
    select count(*) into v_n from organizations;
    if v_n <> 0 then raise exception 'O3 échec : % organisations visibles sans être membre', v_n; end if;
    select count(*) into v_n from memberships;
    if v_n <> 0 then raise exception 'O3 échec : membres visibles sans être membre'; end if;
    reset role;
  end;
  begin
    set local role anon;
    perform 1 from memberships;
    raise exception 'O3 échec : memberships lisible par anon';
  exception when insufficient_privilege then null;
  end;
  begin
    set local role authenticated;
    insert into organizations (slug, nom) values ('pirate', 'Pirate');
    raise exception 'O3 échec : organizations modifiable par authenticated';
  exception when insufficient_privilege then null;
  end;

  -- O4 : fonctions internes non appelables depuis l'appli.
  foreach v_fonction in array array['org_membre_pas_anonyme()', 'org_maj_updated_at()'] loop
    if has_function_privilege('anon', v_fonction, 'execute')
       or has_function_privilege('authenticated', v_fonction, 'execute') then
      raise exception 'O4 échec : % appelable depuis l''appli', v_fonction;
    end if;
  end loop;

  -- O5 : adresse de l'espace (slug).
  insert into organizations (slug, nom, categorie, created_by)
  values ('mairie-essai', 'Mairie d''essai', 'commune', v_vrai) returning id into v_org;
  insert into organizations (slug, nom, categorie)
  values ('btp-essai', 'BTP d''essai', 'btp') returning id into v_org2;
  begin
    insert into organizations (slug, nom) values ('Mairie Essai', 'X');
    raise exception 'O5 échec : slug avec majuscules et espace accepté';
  exception when check_violation then null;
  end;
  begin
    insert into organizations (slug, nom) values ('nouvelle', 'Nom réservé');
    raise exception 'O5 échec : slug réservé accepté';
  exception when check_violation then null;
  end;
  begin
    insert into organizations (slug, nom) values ('mairie-essai', 'Doublon');
    raise exception 'O5 échec : slug en double accepté';
  exception when unique_violation then null;
  end;
  begin
    insert into organizations (slug, nom, categorie) values ('cat-essai', 'Catégorie', 'pirates');
    raise exception 'O5 échec : catégorie inconnue acceptée';
  exception when check_violation then null;
  end;

  -- O6 : un membre a un vrai compte, jamais une session anonyme.
  insert into memberships (organization_id, user_id, role) values (v_org, v_vrai, 'owner');
  begin
    insert into memberships (organization_id, user_id, role) values (v_org, v_anonyme, 'viewer');
    raise exception 'O6 échec : session anonyme acceptée comme membre';
  exception when others then
    if sqlerrm not like '%session_anonyme_interdite%' then
      raise exception '%', case when sqlerrm like 'O6 %' then sqlerrm else 'O6 échec : ' || sqlerrm end;
    end if;
  end;
  begin
    update memberships set user_id = v_anonyme where organization_id = v_org and user_id = v_vrai;
    raise exception 'O6 échec : membre remplacé par une session anonyme';
  exception when others then
    if sqlerrm not like '%session_anonyme_interdite%' then
      raise exception '%', case when sqlerrm like 'O6 %' then sqlerrm else 'O6 échec : ' || sqlerrm end;
    end if;
  end;
  begin
    insert into memberships (organization_id, user_id, role) values (v_org, v_vrai, 'admin');
    raise exception 'O6 échec : même membre ajouté deux fois';
  exception when unique_violation then null;
  end;
  -- Un même compte peut être dans deux organisations.
  insert into memberships (organization_id, user_id, role) values (v_org2, v_vrai, 'viewer');

  -- O7 : invitations.
  insert into invitations (organization_id, email, role, token_hash, invited_by)
  values (v_org, 'agent@mairie.nc', 'operator', extensions.digest('jeton-1', 'sha256'), v_vrai);
  begin
    insert into invitations (organization_id, email, role, token_hash)
    values (v_org, 'chef@mairie.nc', 'owner', extensions.digest('jeton-2', 'sha256'));
    raise exception 'O7 échec : invitation comme propriétaire acceptée';
  exception when check_violation then null;
  end;
  begin
    insert into invitations (organization_id, email, token_hash)
    values (v_org, 'Agent@Mairie.nc', extensions.digest('jeton-3', 'sha256'));
    raise exception 'O7 échec : e-mail avec majuscules accepté';
  exception when check_violation then null;
  end;
  begin
    insert into invitations (organization_id, email, token_hash)
    values (v_org, 'pas-un-email', extensions.digest('jeton-4', 'sha256'));
    raise exception 'O7 échec : e-mail invalide accepté';
  exception when check_violation then null;
  end;
  begin
    insert into invitations (organization_id, email, token_hash)
    values (v_org, 'agent@mairie.nc', extensions.digest('jeton-5', 'sha256'));
    raise exception 'O7 échec : deux invitations en attente pour la même adresse';
  exception when unique_violation then null;
  end;
  begin
    insert into invitations (organization_id, email, token_hash)
    values (v_org, 'autre@mairie.nc', 'jeton-en-clair'::bytea);
    raise exception 'O7 échec : jeton en clair (pas une empreinte) accepté';
  exception when check_violation then null;
  end;
  -- La même adresse peut être invitée par une AUTRE organisation.
  insert into invitations (organization_id, email, token_hash)
  values (v_org2, 'agent@mairie.nc', extensions.digest('jeton-6', 'sha256'));
  -- Après retrait, on peut réinviter.
  update invitations set revoked_at = now() where organization_id = v_org and email = 'agent@mairie.nc';
  insert into invitations (organization_id, email, token_hash)
  values (v_org, 'agent@mairie.nc', extensions.digest('jeton-7', 'sha256'));
  begin
    update invitations set accepted_at = now()
     where organization_id = v_org and revoked_at is not null;
    raise exception 'O7 échec : invitation à la fois retirée et acceptée';
  exception when check_violation then null;
  end;

  -- O8 : abonnements.
  insert into subscriptions (organization_id, plan, statut, mode_paiement)
  values (v_org, 'pro', 'pilote', 'manuel');
  begin
    insert into subscriptions (organization_id) values (v_org);
    raise exception 'O8 échec : deux abonnements pour une organisation';
  exception when unique_violation then null;
  end;
  begin
    insert into subscriptions (organization_id, plan) values (v_org2, 'illimite');
    raise exception 'O8 échec : plan inconnu accepté';
  exception when check_violation then null;
  end;
  begin
    insert into subscriptions (organization_id, mode_paiement, stripe_customer_id)
    values (v_org2, 'manuel', 'cus_essai');
    raise exception 'O8 échec : identifiant Stripe en facturation manuelle';
  exception when check_violation then null;
  end;
  insert into subscriptions (organization_id, mode_paiement, stripe_customer_id)
  values (v_org2, 'stripe', 'cus_essai');

  -- O9 : supprimer une organisation efface ses membres, invitations et
  -- abonnement, sans toucher à l'autre organisation.
  delete from organizations where id = v_org;
  select count(*) into v_n from memberships where organization_id = v_org;
  if v_n <> 0 then raise exception 'O9 échec : membres restés'; end if;
  select count(*) into v_n from invitations where organization_id = v_org;
  if v_n <> 0 then raise exception 'O9 échec : invitations restées'; end if;
  select count(*) into v_n from subscriptions where organization_id = v_org;
  if v_n <> 0 then raise exception 'O9 échec : abonnement resté'; end if;
  select count(*) into v_n from memberships where organization_id = v_org2;
  if v_n <> 1 then raise exception 'O9 échec : l''autre organisation a été touchée'; end if;

  -- O10 : supprimer un compte le retire de ses organisations.
  delete from auth.users where id = v_vrai;
  select count(*) into v_n from memberships where user_id = v_vrai;
  if v_n <> 0 then raise exception 'O10 échec : membre resté après suppression du compte'; end if;

  -- O11 : la migration est inscrite au registre.
  if not exists (select 1 from vigie_migrations where nom = '2026-12-08-02-organisations') then
    raise exception 'O11 échec : migration absente du registre';
  end if;

  -- Ménage (utile en local ; sur le vrai projet tout est annulé de toute façon).
  delete from organizations where id = v_org2;
  delete from auth.users where id in (v_vrai2, v_anonyme);

  raise notice 'ESSAIS ORGANISATIONS OK (11)';
end
$essais_org$;
