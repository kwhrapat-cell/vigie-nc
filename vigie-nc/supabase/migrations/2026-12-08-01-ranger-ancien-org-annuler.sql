-- =====================================================================
-- RETOUR ARRIÈRE de 2026-12-08-01-ranger-ancien-org.sql
--
-- Remet l'ancien système « organisations » dans public, à l'identique
-- (tables, données, règles d'accès, déclencheurs, types, fonctions).
-- À lancer APRÈS 2026-12-08-02-organisations-annuler.sql (les nouvelles
-- tables doivent être retirées d'abord : mêmes noms).
-- Les droits d'accès d'origine pour l'appli ne sont pas remis
-- automatiquement (ils laissaient n'importe qui écrire dans
-- citizen_reports) : voir la fin du script.
-- Ne fait rien si rien n'a été rangé.
-- =====================================================================

do $remettre$
declare
  v_nom text;
  v_fonction regprocedure;
begin
  if to_regnamespace('archive_ancien_org') is null then
    raise notice 'Rien à remettre.';
    return;
  end if;
  if to_regclass('public.organizations') is not null then
    raise exception 'nouvelles_tables_presentes'
      using hint = 'Lancer d''abord 2026-12-08-02-organisations-annuler.sql.';
  end if;

  for v_nom in
    select t.typname from pg_type t
    where t.typnamespace = 'archive_ancien_org'::regnamespace
      and t.typtype = 'e'
  loop
    execute format('alter type archive_ancien_org.%I set schema public', v_nom);
  end loop;

  for v_nom in
    select c.relname from pg_class c
    where c.relnamespace = 'archive_ancien_org'::regnamespace and c.relkind = 'r'
  loop
    execute format('alter table archive_ancien_org.%I set schema public', v_nom);
  end loop;

  for v_fonction in
    select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'archive_ancien_org'::regnamespace
  loop
    execute format('alter function %s set schema public', v_fonction);
  end loop;

  drop schema archive_ancien_org;
end
$remettre$;

do $$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-01-ranger-ancien-org';
  end if;
end $$;

-- Pour rendre aussi les droits d'origine (déconseillé), à lancer à la main :
--   grant select, insert, update, delete on organizations, memberships,
--     organization_zones, citizen_reports, official_alerts, alert_events to authenticated;
--   grant insert on citizen_reports to anon;
--   grant select on official_alerts to anon;
