-- =====================================================================
-- RETOUR ARRIÈRE de 2026-12-08-04-org-signalements.sql
--
-- ATTENTION : efface tous les signalements privés des organisations.
-- Ne touche à rien de l'appli publique. Ré-exécutable.
-- =====================================================================

drop table if exists org_signalements;

do $$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-04-org-signalements';
  end if;
end $$;
