-- =====================================================================
-- Essais des RÈGLES D'ACCÈS des organisations (migration 05, étape 1c).
-- Prouvent qu'une organisation A ne peut JAMAIS lire ni écrire chez B,
-- et que chaque rôle n'a que ce que le tableau validé lui donne.
-- À lancer APRÈS schema.sql et les migrations. Échec = « Axx échec : … ».
-- Sur le vrai projet : seulement dans une transaction annulée à la fin.
-- =====================================================================

-- Se mettre dans la peau d'un compte (comme l'appli connectée), ou
-- redevenir l'administrateur de la base.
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

do $essais_acces$
declare
  a_own uuid := gen_random_uuid();
  a_adm uuid := gen_random_uuid();
  a_op uuid := gen_random_uuid();
  a_view uuid := gen_random_uuid();
  b_own uuid := gen_random_uuid();
  x_user uuid := gen_random_uuid();     -- compte sans organisation
  x_autre uuid := gen_random_uuid();    -- compte avec une autre adresse
  v_anon uuid := gen_random_uuid();     -- session anonyme de l'appli publique
  v_a uuid; v_b uuid;
  v_sig_a uuid; v_sig_b uuid; v_sig_op uuid;
  v_jeton text; v_jeton2 text; v_inv uuid;
  v_n int;
  v_txt text;
  lat0 constant double precision := -22.2700;
  lng0 constant double precision := 166.5800;
begin
  insert into auth.users (id, is_anonymous, email) values
    (a_own, false, 'a.own@essai.nc'), (a_adm, false, 'a.adm@essai.nc'),
    (a_op, false, 'a.op@essai.nc'), (a_view, false, 'a.view@essai.nc'),
    (b_own, false, 'b.own@essai.nc'), (x_user, false, 'x@essai.nc'),
    (x_autre, false, 'autre@essai.nc'), (v_anon, true, null);
  -- Création réservée (migration 06) : ces comptes ont le droit de créer.
  insert into org_createurs (email) values ('a.own@essai.nc'), ('b.own@essai.nc'), ('x@essai.nc')
    on conflict do nothing;

  -- A0 : créer une organisation (le créateur devient propriétaire).
  perform pg_temp.etre(a_own);
  v_a := org_creer('acces-essai-a', 'Organisation A', 'commune');
  perform pg_temp.etre(b_own);
  v_b := org_creer('acces-essai-b', 'Organisation B', 'btp');
  perform pg_temp.admin_base();
  if (select role from memberships where organization_id = v_a and user_id = a_own) <> 'owner' then
    raise exception 'A0 échec : le créateur n''est pas propriétaire';
  end if;
  if not exists (select 1 from subscriptions where organization_id = v_a and statut = 'essai') then
    raise exception 'A0 échec : abonnement d''essai absent';
  end if;
  insert into memberships (organization_id, user_id, role) values
    (v_a, a_adm, 'admin'), (v_a, a_op, 'operator'), (v_a, a_view, 'viewer');
  insert into org_signalements (organization_id, type, lat, lng, created_by)
  values (v_a, 'travaux', lat0, lng0, a_own) returning id into v_sig_a;
  insert into org_signalements (organization_id, type, lat, lng, created_by)
  values (v_b, 'inondation', lat0, lng0, b_own) returning id into v_sig_b;

  -- A1 : chaque membre de A ne voit QUE A, quel que soit son rôle.
  for v_txt in select unnest(array[a_own, a_adm, a_op, a_view])::text loop
    perform pg_temp.etre(v_txt::uuid);
    if (select count(*) from organizations where id = v_b) <> 0
       or (select count(*) from organizations) <> 1 then
      raise exception 'A1 échec : % voit une autre organisation', v_txt;
    end if;
    if exists (select 1 from memberships where organization_id <> v_a) then
      raise exception 'A1 échec : membres de B visibles';
    end if;
    if (select count(*) from memberships) <> 4 then
      raise exception 'A1 échec : membres de A incomplets';
    end if;
    if exists (select 1 from org_signalements where organization_id <> v_a)
       or not exists (select 1 from org_signalements where id = v_sig_a) then
      raise exception 'A1 échec : signalements mal filtrés';
    end if;
    if exists (select 1 from subscriptions where organization_id = v_b)
       or exists (select 1 from invitations where organization_id = v_b) then
      raise exception 'A1 échec : abonnement ou invitations de B visibles';
    end if;
  end loop;

  -- A2 : abonnement et invitations : propriétaire et admin seulement.
  perform pg_temp.etre(a_adm);
  if (select count(*) from subscriptions) <> 1 then raise exception 'A2 échec : admin ne voit pas l''abonnement'; end if;
  perform pg_temp.etre(a_op);
  if (select count(*) from subscriptions) <> 0 then raise exception 'A2 échec : opérateur voit l''abonnement'; end if;
  perform pg_temp.etre(a_view);
  if (select count(*) from subscriptions) <> 0 then raise exception 'A2 échec : lecteur voit l''abonnement'; end if;

  -- A3 : A ne peut JAMAIS écrire chez B (même le propriétaire de A).
  perform pg_temp.etre(a_own);
  begin
    insert into org_signalements (organization_id, type, lat, lng) values (v_b, 'accident', lat0, lng0);
    raise exception 'A3 échec : signalement créé chez B';
  exception when insufficient_privilege then null;
  end;
  update org_signalements set description = 'piraté' where id = v_sig_b;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'A3 échec : signalement de B modifié'; end if;
  delete from org_signalements where id = v_sig_b;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'A3 échec : signalement de B supprimé'; end if;
  update organizations set nom = 'Piratée' where id = v_b;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'A3 échec : organisation B renommée'; end if;
  begin
    perform org_inviter(v_b, 'intrus@essai.nc', 'admin');
    raise exception 'A3 échec : invitation envoyée au nom de B';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A3 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_retirer_membre(v_b, b_own);
    raise exception 'A3 échec : membre de B retiré';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A3 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_changer_role(v_b, b_own, 'viewer');
    raise exception 'A3 échec : rôle changé chez B';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A3 échec : ' || sqlerrm end; end if;
  end;
  -- Déplacer un signalement de A vers B : interdit (colonne non modifiable).
  begin
    update org_signalements set organization_id = v_b where id = v_sig_a;
    raise exception 'A3 échec : signalement déplacé vers B';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();
  if (select description from org_signalements where id = v_sig_b) is not null
     or (select nom from organizations where id = v_b) <> 'Organisation B' then
    raise exception 'A3 échec : données de B changées';
  end if;

  -- A4 : signalements selon le rôle.
  perform pg_temp.etre(a_view);
  begin
    insert into org_signalements (organization_id, type, lat, lng) values (v_a, 'accident', lat0, lng0);
    raise exception 'A4 échec : le lecteur a créé un signalement';
  exception when insufficient_privilege then null;
  end;
  update org_signalements set description = 'x' where id = v_sig_a;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'A4 échec : le lecteur a modifié un signalement'; end if;
  perform pg_temp.etre(a_op);
  insert into org_signalements (organization_id, type, lat, lng, lieu)
  values (v_a, 'chaussee_degradee', lat0, lng0, 'RP1') returning id into v_sig_op;
  if (select created_by from org_signalements where id = v_sig_op) <> a_op then
    raise exception 'A4 échec : auteur mal enregistré';
  end if;
  begin
    insert into org_signalements (organization_id, type, lat, lng, created_by)
    values (v_a, 'accident', lat0, lng0, a_own);
    raise exception 'A4 échec : auteur usurpé';
  exception when insufficient_privilege then null;
  end;
  update org_signalements set statut = 'resolu', resolu_le = now() where id = v_sig_a;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception 'A4 échec : l''opérateur ne peut pas résoudre'; end if;
  delete from org_signalements where id = v_sig_a;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'A4 échec : l''opérateur a supprimé le signalement d''un autre'; end if;
  delete from org_signalements where id = v_sig_op;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception 'A4 échec : l''opérateur ne peut pas supprimer le sien'; end if;
  perform pg_temp.etre(a_adm);
  delete from org_signalements where id = v_sig_a;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception 'A4 échec : l''admin ne peut pas supprimer'; end if;

  -- A5 : organisation : nom par owner/admin ; jamais le statut ni l'adresse.
  update organizations set nom = 'Organisation A2' where id = v_a;
  get diagnostics v_n = row_count;
  if v_n <> 1 then raise exception 'A5 échec : l''admin ne peut pas renommer'; end if;
  perform pg_temp.etre(a_op);
  update organizations set nom = 'Par opérateur' where id = v_a;
  get diagnostics v_n = row_count;
  if v_n <> 0 then raise exception 'A5 échec : l''opérateur a renommé'; end if;
  perform pg_temp.etre(a_own);
  begin
    update organizations set statut = 'supprimee' where id = v_a;
    raise exception 'A5 échec : statut modifiable directement';
  exception when insufficient_privilege then null;
  end;
  begin
    update organizations set slug = 'vol-adresse' where id = v_a;
    raise exception 'A5 échec : adresse modifiable directement';
  exception when insufficient_privilege then null;
  end;

  -- A6 : membres, invitations, abonnements : aucune écriture directe.
  begin
    insert into memberships (organization_id, user_id, role) values (v_a, x_user, 'owner');
    raise exception 'A6 échec : membre ajouté directement';
  exception when insufficient_privilege then null;
  end;
  begin
    update memberships set role = 'owner' where user_id = a_view;
    raise exception 'A6 échec : rôle changé directement';
  exception when insufficient_privilege then null;
  end;
  begin
    update subscriptions set plan = 'entreprise', statut = 'actif' where organization_id = v_a;
    raise exception 'A6 échec : abonnement modifié depuis l''appli';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into invitations (organization_id, email, token_hash)
    values (v_a, 'x@essai.nc', decode(repeat('ab', 32), 'hex'));
    raise exception 'A6 échec : invitation créée directement';
  exception when insufficient_privilege then null;
  end;

  -- A7 : gestion des membres selon le rôle.
  perform pg_temp.etre(a_op);
  begin
    perform org_changer_role(v_a, a_view, 'admin');
    raise exception 'A7 échec : l''opérateur a changé un rôle';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A7 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(a_adm);
  begin
    perform org_changer_role(v_a, a_view, 'owner');
    raise exception 'A7 échec : l''admin a nommé un propriétaire';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A7 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_changer_role(v_a, a_own, 'viewer');
    raise exception 'A7 échec : l''admin a rétrogradé le propriétaire';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A7 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_retirer_membre(v_a, a_own);
    raise exception 'A7 échec : l''admin a retiré le propriétaire';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A7 échec : ' || sqlerrm end; end if;
  end;
  perform org_changer_role(v_a, a_view, 'operator');
  perform org_changer_role(v_a, a_view, 'viewer');
  -- Le dernier propriétaire ne peut ni partir, ni se rétrograder.
  perform pg_temp.etre(a_own);
  begin
    perform org_quitter(v_a);
    raise exception 'A7 échec : le dernier propriétaire est parti';
  exception when others then
    if sqlerrm not like '%dernier_proprietaire%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A7 échec : ' || sqlerrm end; end if;
  end;
  begin
    perform org_changer_role(v_a, a_own, 'admin');
    raise exception 'A7 échec : le dernier propriétaire s''est rétrogradé';
  exception when others then
    if sqlerrm not like '%dernier_proprietaire%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A7 échec : ' || sqlerrm end; end if;
  end;
  -- Après avoir nommé un 2e propriétaire, il peut se rétrograder.
  perform org_changer_role(v_a, a_adm, 'owner');
  perform org_changer_role(v_a, a_own, 'admin');
  perform pg_temp.etre(a_adm);
  perform org_changer_role(v_a, a_own, 'owner');
  perform org_changer_role(v_a, a_adm, 'admin');

  -- A8 : invitations.
  perform pg_temp.etre(a_op);
  begin
    perform org_inviter(v_a, 'x@essai.nc', 'viewer');
    raise exception 'A8 échec : l''opérateur a invité';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(a_adm);
  begin
    perform org_inviter(v_a, 'x@essai.nc', 'owner');
    raise exception 'A8 échec : invitation comme propriétaire';
  exception when others then
    if sqlerrm not like '%role_interdit%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  v_jeton := org_inviter(v_a, 'X@Essai.nc ', 'operator');
  perform pg_temp.admin_base();
  if exists (select 1 from invitations where token_hash = convert_to(v_jeton, 'UTF8')) then
    raise exception 'A8 échec : jeton gardé en clair';
  end if;
  -- Mauvaise adresse, session anonyme, jeton inventé : refusés.
  perform pg_temp.etre(x_autre);
  begin
    perform org_accepter_invitation(v_jeton);
    raise exception 'A8 échec : invitation acceptée avec une autre adresse';
  exception when others then
    if sqlerrm not like '%invitation_invalide%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(v_anon);
  begin
    perform org_accepter_invitation(v_jeton);
    raise exception 'A8 échec : invitation acceptée par une session anonyme';
  exception when others then
    if sqlerrm not like '%compte_requis%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(x_user);
  begin
    perform org_accepter_invitation(repeat('0', 64));
    raise exception 'A8 échec : jeton inventé accepté';
  exception when others then
    if sqlerrm not like '%invitation_invalide%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  -- Bonne adresse : accepté une fois, pas deux.
  if org_accepter_invitation(v_jeton) <> v_a then raise exception 'A8 échec : mauvaise organisation'; end if;
  if org_role_de(v_a) <> 'operator' then raise exception 'A8 échec : rôle de l''invitation non appliqué'; end if;
  begin
    perform org_accepter_invitation(v_jeton);
    raise exception 'A8 échec : invitation utilisée deux fois';
  exception when others then
    if sqlerrm not like '%invitation_invalide%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  -- Expirée et retirée : refusées. B ne peut pas retirer une invitation de A.
  perform pg_temp.etre(a_own);
  v_jeton := org_inviter(v_a, 'autre@essai.nc', 'viewer');
  v_jeton2 := org_inviter(v_a, 'b.own@essai.nc', 'viewer');
  perform pg_temp.admin_base();
  update invitations set expires_at = now() - interval '1 minute'
   where token_hash = digest(v_jeton, 'sha256');
  select id into v_inv from invitations where token_hash = digest(v_jeton2, 'sha256');
  perform pg_temp.etre(b_own);
  begin
    perform org_retirer_invitation(v_inv);
    raise exception 'A8 échec : B a retiré une invitation de A';
  exception when others then
    if sqlerrm not like '%acces_refuse%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(a_own);
  perform org_retirer_invitation(v_inv);
  perform pg_temp.etre(x_autre);
  begin
    perform org_accepter_invitation(v_jeton);
    raise exception 'A8 échec : invitation expirée acceptée';
  exception when others then
    if sqlerrm not like '%invitation_invalide%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.etre(b_own);
  begin
    perform org_accepter_invitation(v_jeton2);
    raise exception 'A8 échec : invitation retirée acceptée';
  exception when others then
    if sqlerrm not like '%invitation_invalide%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A8 échec : ' || sqlerrm end; end if;
  end;
  if (select count(*) from organizations) <> 1 then raise exception 'A8 échec : B est entré chez A'; end if;

  -- A9 : un ancien membre ne voit plus rien.
  perform pg_temp.etre(a_own);
  perform org_retirer_membre(v_a, x_user);
  perform pg_temp.etre(x_user);
  if (select count(*) from organizations) <> 0 or (select count(*) from org_signalements) <> 0
     or (select count(*) from memberships) <> 0 then
    raise exception 'A9 échec : l''ancien membre voit encore des données';
  end if;
  perform pg_temp.etre(a_view);
  perform org_quitter(v_a);
  if (select count(*) from organizations) <> 0 then raise exception 'A9 échec : visible après avoir quitté'; end if;

  -- A10 : session anonyme de l'appli publique : rien, jamais.
  perform pg_temp.etre(v_anon);
  if (select count(*) from organizations) + (select count(*) from memberships)
     + (select count(*) from org_signalements) + (select count(*) from invitations)
     + (select count(*) from subscriptions) <> 0 then
    raise exception 'A10 échec : la session anonyme voit des données';
  end if;
  begin
    perform org_creer('anonyme-essai', 'Anonyme', 'autre');
    raise exception 'A10 échec : organisation créée par une session anonyme';
  exception when others then
    if sqlerrm not like '%compte_requis%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A10 échec : ' || sqlerrm end; end if;
  end;
  perform pg_temp.admin_base();
  execute 'set local role anon';
  begin
    perform 1 from org_signalements;
    raise exception 'A10 échec : anon lit les signalements privés';
  exception when insufficient_privilege then null;
  end;
  begin
    perform org_creer('anon-essai', 'Anon', 'autre');
    raise exception 'A10 échec : anon peut appeler org_creer';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();

  -- A11 : création : adresse réservée refusée ; 3 par jour au plus.
  perform pg_temp.etre(x_user);
  begin
    perform org_creer('admin', 'Réservée', 'autre');
    raise exception 'A11 échec : adresse réservée acceptée';
  exception when check_violation then null;
  end;
  perform org_creer('acces-essai-x1', 'X1', 'autre');
  perform org_creer('acces-essai-x2', 'X2', 'autre');
  perform org_creer('acces-essai-x3', 'X3', 'autre');
  begin
    perform org_creer('acces-essai-x4', 'X4', 'autre');
    raise exception 'A11 échec : 4e création dans la journée';
  exception when others then
    if sqlerrm not like '%trop_de_creations%' then raise exception '%', case when sqlerrm like 'A% échec%' then sqlerrm else 'A11 échec : ' || sqlerrm end; end if;
  end;

  -- A12 : organisation suspendue : lisible, plus d'écriture ; supprimée : invisible.
  perform pg_temp.admin_base();
  update organizations set statut = 'suspendu' where id = v_a;
  perform pg_temp.etre(a_op);
  if (select count(*) from organizations) <> 1 then raise exception 'A12 échec : suspendue non lisible'; end if;
  begin
    insert into org_signalements (organization_id, type, lat, lng) values (v_a, 'accident', lat0, lng0);
    raise exception 'A12 échec : écriture dans une organisation suspendue';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.admin_base();
  update organizations set statut = 'supprimee' where id = v_a;
  perform pg_temp.etre(a_own);
  if (select count(*) from organizations) <> 0 then raise exception 'A12 échec : supprimée encore visible'; end if;

  -- A13 : supprimer l'organisation ou le compte du dernier propriétaire
  -- reste possible (le garde-fou ne bloque que l'appli).
  perform pg_temp.admin_base();
  delete from organizations where id = v_b;
  delete from auth.users where id = a_own;

  -- Ménage.
  delete from organizations where slug like 'acces-essai-%';
  delete from auth.users where id in (a_adm, a_op, a_view, b_own, x_user, x_autre, v_anon);
  raise notice 'ESSAIS ACCÈS ORGANISATIONS OK (13)';
end
$essais_acces$;
