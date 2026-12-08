-- =====================================================================
-- Vigie NC Organisations — 05 (étape 1c) : RÈGLES D'ACCÈS.
--
-- Un membre ne voit QUE les données de ses organisations ; seuls les rôles
-- prévus peuvent modifier (tableau validé par Patrice le 08/12/2026) :
--
--                                    owner admin operator viewer
--   voir l'organisation, membres,
--     signalements privés              ✓     ✓      ✓       ✓
--   créer / modifier un signalement    ✓     ✓      ✓       ✗
--   supprimer un signalement           ✓     ✓    les siens   ✗
--   inviter, retirer, changer un rôle  ✓   ✓ (pas un owner)  ✗ ✗
--   modifier le nom                    ✓     ✓      ✗       ✗
--   voir l'abonnement                  ✓     ✓      ✗       ✗
--   nommer un autre propriétaire       ✓     ✗      ✗       ✗
--   quitter                            ✓ (s'il reste un owner) ✓ ✓ ✓
--
-- Toujours au moins un propriétaire. L'abonnement n'est jamais modifié
-- depuis l'appli. Une organisation « suspendu » reste lisible, sans
-- écriture ; « supprimee » n'est plus visible.
-- Les sessions anonymes de l'appli publique (rôle authenticated aussi)
-- ne sont membres de rien : elles ne voient rien et ne créent rien.
--
-- Ré-exécutable. Si 02 ou 04 sont relancés, relancer aussi celui-ci
-- (ils retirent les droits). Retour arrière : …-05-acces-organisations-annuler.sql
-- =====================================================================

do $$
begin
  if to_regclass('public.org_signalements') is null then
    raise exception 'migrations_precedentes_absentes'
      using hint = 'Lancer d''abord les scripts 01 à 04.';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Qui suis-je dans cette organisation ? (null = rien)
-- ---------------------------------------------------------------------
create or replace function org_role_de(p_org uuid)
returns org_role
language sql
stable
security definer
set search_path = public, extensions
as $$
  select m.role
  from memberships m
  join organizations o on o.id = m.organization_id
  where m.organization_id = p_org
    and m.user_id = auth.uid()
    and o.statut in ('actif', 'suspendu')
$$;

create or replace function org_est_membre(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select org_role_de(p_org) is not null
$$;

-- Pour écrire : le rôle demandé ET une organisation active.
create or replace function org_peut(p_org uuid, p_roles org_role[])
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select coalesce(org_role_de(p_org) = any (p_roles), false)
     and exists (select 1 from organizations where id = p_org and statut = 'actif')
$$;

-- Compte avec e-mail (pas une session anonyme), sinon erreur.
create or replace function org_compte_requis()
returns uuid
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null or not exists (select 1 from auth.users
                                  where id = v_uid and not coalesce(is_anonymous, false)) then
    raise exception 'compte_requis' using hint = 'Connecte-toi avec ton adresse e-mail.';
  end if;
  return v_uid;
end;
$$;

-- ---------------------------------------------------------------------
-- Toujours au moins un propriétaire (sauf organisation ou compte supprimé).
-- ---------------------------------------------------------------------
create or replace function org_garder_un_proprietaire()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if old.role = 'owner'
     and (tg_op = 'DELETE' or new.role <> 'owner')
     and exists (select 1 from organizations where id = old.organization_id)
     and exists (select 1 from auth.users where id = old.user_id)
     and not exists (select 1 from memberships
                     where organization_id = old.organization_id and role = 'owner'
                       and user_id <> old.user_id) then
    raise exception 'dernier_proprietaire'
      using hint = 'Nomme d''abord un autre propriétaire.';
  end if;
  return null;
end;
$$;

drop trigger if exists trg_org_garder_un_proprietaire on memberships;
create trigger trg_org_garder_un_proprietaire
  after update of role or delete on memberships
  for each row execute function org_garder_un_proprietaire();

-- ---------------------------------------------------------------------
-- Règles RLS (lecture et écritures directes autorisées)
-- ---------------------------------------------------------------------
drop policy if exists org_lecture on organizations;
create policy org_lecture on organizations for select to authenticated
  using (org_est_membre(id));
drop policy if exists org_modifier on organizations;
create policy org_modifier on organizations for update to authenticated
  using (org_peut(id, array['owner', 'admin']::org_role[]))
  with check (org_peut(id, array['owner', 'admin']::org_role[]));

drop policy if exists membres_lecture on memberships;
create policy membres_lecture on memberships for select to authenticated
  using (org_est_membre(organization_id));

drop policy if exists invitations_lecture on invitations;
create policy invitations_lecture on invitations for select to authenticated
  using (org_role_de(organization_id) in ('owner', 'admin'));

drop policy if exists abonnement_lecture on subscriptions;
create policy abonnement_lecture on subscriptions for select to authenticated
  using (org_role_de(organization_id) in ('owner', 'admin'));

alter table org_signalements alter column created_by set default auth.uid();
drop policy if exists sig_lecture on org_signalements;
create policy sig_lecture on org_signalements for select to authenticated
  using (org_est_membre(organization_id));
drop policy if exists sig_creer on org_signalements;
create policy sig_creer on org_signalements for insert to authenticated
  with check (org_peut(organization_id, array['owner', 'admin', 'operator']::org_role[])
              and created_by = auth.uid());
drop policy if exists sig_modifier on org_signalements;
create policy sig_modifier on org_signalements for update to authenticated
  using (org_peut(organization_id, array['owner', 'admin', 'operator']::org_role[]))
  with check (org_peut(organization_id, array['owner', 'admin', 'operator']::org_role[]));
drop policy if exists sig_supprimer on org_signalements;
create policy sig_supprimer on org_signalements for delete to authenticated
  using (org_peut(organization_id, array['owner', 'admin']::org_role[])
         or (org_peut(organization_id, array['operator']::org_role[])
             and created_by = auth.uid()));

-- Droits : lecture filtrée par les règles ; écritures directes seulement
-- sur les colonnes prévues (ni changer d'organisation, ni d'auteur, ni de
-- statut d'organisation). Le reste passe par les fonctions ci-dessous.
revoke all on organizations, memberships, invitations, subscriptions, org_signalements
  from anon, authenticated;
grant select on organizations, memberships, invitations, subscriptions, org_signalements
  to authenticated;
grant update (nom, categorie) on organizations to authenticated;
grant insert (organization_id, type, lat, lng, lieu, description, statut, resolu_le, created_by)
  on org_signalements to authenticated;
grant update (type, lat, lng, lieu, description, statut, resolu_le)
  on org_signalements to authenticated;
grant delete on org_signalements to authenticated;

-- ---------------------------------------------------------------------
-- Actions (fonctions) : chacune vérifie le compte et le rôle.
-- ---------------------------------------------------------------------

-- Créer une organisation : le créateur en devient propriétaire,
-- abonnement « essai ». 3 créations par compte et par 24 h au plus.
create or replace function org_creer(p_slug text, p_nom text, p_categorie text default 'autre')
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_org uuid;
begin
  if (select count(*) from organizations
      where created_by = v_uid and created_at > now() - interval '24 hours') >= 3 then
    raise exception 'trop_de_creations';
  end if;
  insert into organizations (slug, nom, categorie, created_by)
  values (lower(btrim(p_slug)), btrim(p_nom), coalesce(p_categorie, 'autre'), v_uid)
  returning id into v_org;
  insert into memberships (organization_id, user_id, role) values (v_org, v_uid, 'owner');
  insert into subscriptions (organization_id) values (v_org);
  return v_org;
end;
$$;

-- Inviter : renvoie le jeton (à mettre dans le lien de l'e-mail) ; seule
-- son empreinte est gardée. 50 invitations en attente par organisation.
create or replace function org_inviter(p_org uuid, p_email text, p_role org_role default 'viewer')
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_jeton text := encode(gen_random_bytes(32), 'hex');
begin
  if not org_peut(p_org, array['owner', 'admin']::org_role[]) then
    raise exception 'acces_refuse';
  end if;
  if p_role = 'owner' then
    raise exception 'role_interdit' using hint = 'Un propriétaire se nomme parmi les membres.';
  end if;
  if (select count(*) from invitations
      where organization_id = p_org and accepted_at is null and revoked_at is null
        and expires_at > now()) >= 50 then
    raise exception 'trop_d_invitations';
  end if;
  -- Une ancienne invitation en attente pour la même adresse est remplacée.
  update invitations set revoked_at = now()
   where organization_id = p_org and email = lower(btrim(p_email))
     and accepted_at is null and revoked_at is null;
  insert into invitations (organization_id, email, role, token_hash, invited_by)
  values (p_org, lower(btrim(p_email)), p_role, digest(v_jeton, 'sha256'), v_uid);
  return v_jeton;
end;
$$;

create or replace function org_retirer_invitation(p_invitation uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_org uuid;
begin
  perform org_compte_requis();
  select organization_id into v_org from invitations where id = p_invitation;
  if v_org is null or not org_peut(v_org, array['owner', 'admin']::org_role[]) then
    raise exception 'acces_refuse';
  end if;
  update invitations set revoked_at = now()
   where id = p_invitation and accepted_at is null and revoked_at is null;
end;
$$;

-- Accepter : le compte doit avoir l'adresse de l'invitation ; lien valable
-- une seule fois, ni expiré, ni retiré. Renvoie l'organisation.
create or replace function org_accepter_invitation(p_jeton text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_inv invitations%rowtype;
begin
  select * into v_inv from invitations
   where token_hash = digest(coalesce(p_jeton, ''), 'sha256')
   for update;
  if v_inv.id is null or v_inv.accepted_at is not null or v_inv.revoked_at is not null
     or v_inv.expires_at <= now()
     or not exists (select 1 from organizations where id = v_inv.organization_id and statut = 'actif')
     or v_inv.email is distinct from (select lower(email) from auth.users where id = v_uid) then
    -- Même message dans tous les cas : ne rien révéler.
    raise exception 'invitation_invalide';
  end if;
  insert into memberships (organization_id, user_id, role, invited_by)
  values (v_inv.organization_id, v_uid, v_inv.role, v_inv.invited_by)
  on conflict (organization_id, user_id) do nothing;
  update invitations set accepted_at = now(), accepted_by = v_uid where id = v_inv.id;
  return v_inv.organization_id;
end;
$$;

-- Changer le rôle d'un membre. Admin : ni nommer un propriétaire, ni
-- toucher à un propriétaire.
create or replace function org_changer_role(p_org uuid, p_user uuid, p_role org_role)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actuel org_role;
begin
  perform org_compte_requis();
  select role into v_actuel from memberships where organization_id = p_org and user_id = p_user;
  if v_actuel is null
     or not org_peut(p_org, array['owner', 'admin']::org_role[])
     or (org_role_de(p_org) = 'admin' and (p_role = 'owner' or v_actuel = 'owner')) then
    raise exception 'acces_refuse';
  end if;
  update memberships set role = p_role where organization_id = p_org and user_id = p_user;
end;
$$;

-- Retirer un membre (pas soi-même : voir org_quitter).
create or replace function org_retirer_membre(p_org uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_actuel org_role;
begin
  select role into v_actuel from memberships where organization_id = p_org and user_id = p_user;
  if v_actuel is null or p_user = v_uid
     or not org_peut(p_org, array['owner', 'admin']::org_role[])
     or (org_role_de(p_org) = 'admin' and v_actuel = 'owner') then
    raise exception 'acces_refuse';
  end if;
  delete from memberships where organization_id = p_org and user_id = p_user;
end;
$$;

create or replace function org_quitter(p_org uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
begin
  if not exists (select 1 from memberships where organization_id = p_org and user_id = v_uid) then
    raise exception 'acces_refuse';
  end if;
  delete from memberships where organization_id = p_org and user_id = v_uid;
end;
$$;

-- ---------------------------------------------------------------------
-- Droits d'exécution : jamais anon ; les fonctions internes à personne.
-- ---------------------------------------------------------------------
revoke execute on function org_role_de(uuid) from public, anon;
revoke execute on function org_est_membre(uuid) from public, anon;
revoke execute on function org_peut(uuid, org_role[]) from public, anon;
grant execute on function org_role_de(uuid) to authenticated;
grant execute on function org_est_membre(uuid) to authenticated;
grant execute on function org_peut(uuid, org_role[]) to authenticated;
revoke execute on function org_compte_requis() from public, anon, authenticated;
revoke execute on function org_garder_un_proprietaire() from public, anon, authenticated;

revoke execute on function org_creer(text, text, text) from public, anon;
revoke execute on function org_inviter(uuid, text, org_role) from public, anon;
revoke execute on function org_retirer_invitation(uuid) from public, anon;
revoke execute on function org_accepter_invitation(text) from public, anon;
revoke execute on function org_changer_role(uuid, uuid, org_role) from public, anon;
revoke execute on function org_retirer_membre(uuid, uuid) from public, anon;
revoke execute on function org_quitter(uuid) from public, anon;
grant execute on function org_creer(text, text, text) to authenticated;
grant execute on function org_inviter(uuid, text, org_role) to authenticated;
grant execute on function org_retirer_invitation(uuid) to authenticated;
grant execute on function org_accepter_invitation(text) to authenticated;
grant execute on function org_changer_role(uuid, uuid, org_role) to authenticated;
grant execute on function org_retirer_membre(uuid, uuid) to authenticated;
grant execute on function org_quitter(uuid) to authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-05-acces-organisations')
on conflict (nom) do nothing;
