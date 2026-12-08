-- =====================================================================
-- RETOUR ARRIÈRE de 2026-12-08-03-reprise-ancien-org.sql
--
-- Retire des nouvelles tables les organisations reprises de l'ancien
-- système (et, par cascade, leurs membres, invitations et abonnement).
-- L'archive n'est pas touchée. Ne fait rien si rien n'a été repris.
-- =====================================================================

do $annuler$
begin
  if to_regclass('archive_ancien_org.organizations') is not null
     and to_regclass('public.organizations') is not null
     and exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'organizations'
                   and column_name = 'nom') then
    execute 'delete from public.organizations
             where id in (select id from archive_ancien_org.organizations)';
  end if;
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-03-reprise-ancien-org';
  end if;
end
$annuler$;
