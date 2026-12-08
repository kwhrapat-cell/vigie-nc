-- =====================================================================
-- RETOUR ARRIÈRE de 2026-12-08-05-acces-organisations.sql
--
-- Retire les règles d'accès et les actions : les tables redeviennent
-- totalement verrouillées pour l'appli (état des étapes 1a et 1b).
-- Aucune donnée n'est effacée. Ré-exécutable.
-- =====================================================================

do $annuler$
begin
  if to_regclass('public.organizations') is not null then
    drop policy if exists org_lecture on organizations;
    drop policy if exists org_modifier on organizations;
    revoke all on organizations from anon, authenticated;
  end if;
  if to_regclass('public.memberships') is not null then
    drop policy if exists membres_lecture on memberships;
    drop trigger if exists trg_org_garder_un_proprietaire on memberships;
    revoke all on memberships from anon, authenticated;
  end if;
  if to_regclass('public.invitations') is not null then
    drop policy if exists invitations_lecture on invitations;
    revoke all on invitations from anon, authenticated;
  end if;
  if to_regclass('public.subscriptions') is not null then
    drop policy if exists abonnement_lecture on subscriptions;
    revoke all on subscriptions from anon, authenticated;
  end if;
  if to_regclass('public.org_signalements') is not null then
    drop policy if exists sig_lecture on org_signalements;
    drop policy if exists sig_creer on org_signalements;
    drop policy if exists sig_modifier on org_signalements;
    drop policy if exists sig_supprimer on org_signalements;
    alter table org_signalements alter column created_by drop default;
    revoke all on org_signalements from anon, authenticated;
  end if;
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-05-acces-organisations';
  end if;
end
$annuler$;

drop function if exists org_creer(text, text, text);
drop function if exists org_inviter(uuid, text, org_role);
drop function if exists org_retirer_invitation(uuid);
drop function if exists org_accepter_invitation(text);
drop function if exists org_changer_role(uuid, uuid, org_role);
drop function if exists org_retirer_membre(uuid, uuid);
drop function if exists org_quitter(uuid);
drop function if exists org_garder_un_proprietaire();
drop function if exists org_compte_requis();
drop function if exists org_peut(uuid, org_role[]);
drop function if exists org_est_membre(uuid);
drop function if exists org_role_de(uuid);
