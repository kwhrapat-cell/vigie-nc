-- =====================================================================
-- Vigie NC Organisations — 01 : ranger l'ANCIEN système « organisations ».
--
-- Un premier système d'organisations (créé vers le 19/11/2026, absent du
-- dépôt, utilisé par aucun écran) porte les mêmes noms de tables que le
-- nouveau. Ce script le RANGE, sans rien effacer, dans le schéma
-- archive_ancien_org : tables avec leurs données, règles d'accès,
-- déclencheurs, types et fonctions. Ce schéma n'est pas visible depuis
-- l'appli ni l'API.
--
-- Ne touche PAS aux modérateurs (table moderateurs, codes, périmètres),
-- ni à rien de l'appli publique.
-- Ne fait rien si l'ancien système n'est pas là (base neuve, 2e passage).
--
-- Retour arrière : 2026-12-08-01-ranger-ancien-org-annuler.sql
-- (remet tout dans public, à l'identique).
-- =====================================================================

create table if not exists vigie_migrations (
  nom text primary key,
  appliquee_le timestamptz not null default now()
);
alter table vigie_migrations enable row level security;
revoke all on vigie_migrations from anon, authenticated;

do $ranger$
declare
  v_nom text;
  v_fonction regprocedure;
  -- Tables de l'ancien système.
  c_tables constant text[] := array['alert_events', 'official_alerts',
    'citizen_reports', 'organization_zones', 'memberships', 'organizations'];
  -- Types de l'ancien système (report_type, celui de l'appli, n'en fait pas partie).
  c_types constant text[] := array['user_role', 'alert_status',
    'incident_status', 'incident_type'];
  -- Fonctions de l'ancien système (aucune n'est dans schema.sql).
  c_fonctions constant text[] := array[
    'assign_organization_to_report', 'create_alert_from_report',
    'find_organization_by_location', 'get_active_alerts',
    'get_agent_performance', 'get_agent_performance_custom',
    'get_alert_details', 'get_alert_history', 'get_alert_type_performance',
    'get_alert_type_performance_custom', 'get_alert_type_zone_performance_custom',
    'get_citizen_participation', 'get_citizen_report_details',
    'get_custom_period_stats', 'get_daily_stats', 'get_hourly_activity_stats',
    'get_incident_type_stats', 'get_monthly_activity_stats',
    'get_organization_stats', 'get_paused_alerts', 'get_pending_reports',
    'get_processing_performance', 'get_recent_resolved_alerts',
    'get_report_quality_stats', 'get_status_stats', 'get_weekday_activity_stats',
    'get_zone_coverage_stats', 'get_zone_coverage_stats_custom',
    'has_org_role', 'is_org_member', 'log_alert_status_change',
    'pause_official_alert', 'prevent_duplicate_report', 'publish_official_alert',
    'republish_official_alert', 'resolve_official_alert', 'review_citizen_report',
    'search_organization_data', 'set_updated_at', 'update_draft_alert'];
begin
  -- L'ancien système se reconnaît à la colonne « name » d'organizations
  -- (le nouveau a « nom »).
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'organizations'
                   and column_name = 'name') then
    raise notice 'Ancien système absent : rien à ranger.';
    return;
  end if;

  create schema if not exists archive_ancien_org;
  revoke all on schema archive_ancien_org from public, anon, authenticated;

  foreach v_nom in array c_tables loop
    if to_regclass('public.' || v_nom) is not null then
      execute format('alter table public.%I set schema archive_ancien_org', v_nom);
      execute format('revoke all on archive_ancien_org.%I from anon, authenticated', v_nom);
    end if;
  end loop;

  foreach v_nom in array c_types loop
    if to_regtype('public.' || v_nom) is not null then
      execute format('alter type public.%I set schema archive_ancien_org', v_nom);
    end if;
  end loop;

  for v_fonction in
    select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.proname = any (c_fonctions)
  loop
    execute format('alter function %s set schema archive_ancien_org', v_fonction);
  end loop;

  for v_fonction in
    select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'archive_ancien_org'::regnamespace
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', v_fonction);
  end loop;

  raise notice 'Ancien système rangé dans archive_ancien_org.';
end
$ranger$;

insert into vigie_migrations (nom) values ('2026-12-08-01-ranger-ancien-org')
on conflict (nom) do nothing;
