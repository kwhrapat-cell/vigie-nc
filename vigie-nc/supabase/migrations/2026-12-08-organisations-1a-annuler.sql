-- =====================================================================
-- RETOUR ARRIÈRE de 2026-12-08-organisations-1a.sql
--
-- ATTENTION : efface les organisations, leurs membres, invitations et
-- abonnements (toutes les données de ces tables). Ne touche à rien de
-- l'appli publique (signalements, votes, alertes…).
-- Ré-exécutable : ne fait rien si la migration n'est pas passée.
-- =====================================================================

drop table if exists subscriptions;
drop table if exists invitations;
drop table if exists memberships;
drop table if exists organizations;

drop function if exists org_membre_pas_anonyme();
drop function if exists org_maj_updated_at();

drop type if exists org_role;

-- Le registre vigie_migrations reste (il servira aux migrations suivantes).
do $$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-organisations-1a';
  end if;
end $$;
