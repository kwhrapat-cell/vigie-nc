-- =====================================================================
-- Retour arrière de 2026-12-12-15-abonnement-droits.sql : l'abonnement
-- ne limite plus aucun droit (comme avant). Les abonnements eux-mêmes et
-- leurs dates sont gardés ; le journal des abonnements est effacé.
-- =====================================================================

do $tables$
begin
  if to_regclass('public.org_signalements') is not null then
    drop trigger if exists trg_org_abonnement_signalements on org_signalements;
  end if;
  if to_regclass('public.org_publications') is not null then
    drop trigger if exists trg_org_abonnement_publications on org_publications;
  end if;
  if to_regclass('public.invitations') is not null then
    drop trigger if exists trg_org_abonnement_invitations on invitations;
  end if;
  if to_regclass('public.memberships') is not null then
    drop trigger if exists trg_org_abonnement_membres on memberships;
  end if;
  if to_regclass('public.subscriptions') is not null then
    drop trigger if exists trg_org_abonnement_essai_defaut on subscriptions;
    drop trigger if exists trg_org_abonnement_noter on subscriptions;
  end if;
end
$tables$;

drop function if exists vigie_abonnement_activer(text, text, date, text);
drop function if exists org_abonnement_garde_membre();
drop function if exists org_abonnement_garde_invitation();
drop function if exists org_abonnement_garde_publication();
drop function if exists org_abonnement_garde_signalement();
drop function if exists org_exiger_abonnement(uuid);
drop function if exists org_abonnement_noter();
drop function if exists org_abonnement_essai_defaut();
drop function if exists org_abonnement_etat(uuid);
drop function if exists org_abonnement_valide(uuid);
drop function if exists org_abonnement_acces(text, timestamptz);
drop function if exists org_grace_jours();
drop function if exists org_essai_jours();
drop table if exists org_abonnements_journal;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-12-15-abonnement-droits';
  end if;
end
$registre$;
