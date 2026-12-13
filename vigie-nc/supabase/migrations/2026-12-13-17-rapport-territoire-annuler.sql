-- =====================================================================
-- Retour arrière de 2026-12-13-17-rapport-territoire.sql : plus de
-- Rapport du territoire (les rapports enregistrés sont effacés).
-- =====================================================================

do $cron$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron')
     and exists (select 1 from cron.job where jobname = 'vigie-rapports-hebdo') then
    perform cron.unschedule('vigie-rapports-hebdo');
  end if;
end
$cron$;

drop function if exists vigie_rapports_appeler();
drop function if exists org_rapports_liste(uuid);
drop function if exists org_rapports_hebdo_preparer(text);
drop function if exists org_rapport_enregistrer(text, uuid, jsonb, text);
drop function if exists org_rapport_demander(uuid, text);
drop function if exists org_rapport_donnees(uuid, timestamptz, timestamptz);
drop function if exists org_rapport_inclus(uuid);
drop function if exists org_rapport_max_heure();
drop function if exists org_rapports_max_jour();
drop table if exists org_rapports;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-13-17-rapport-territoire';
  end if;
end
$registre$;
