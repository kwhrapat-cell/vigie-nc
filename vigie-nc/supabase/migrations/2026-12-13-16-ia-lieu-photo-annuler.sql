-- =====================================================================
-- Retour arrière de 2026-12-13-16-ia-lieu-photo.sql : plus de lecture
-- de photo par l'IA dans les espaces (la trace des appels est effacée).
-- =====================================================================

drop function if exists org_ia_lieu_autoriser(uuid);
drop function if exists org_ia_lieu_max_heure();
drop table if exists org_ia_appels;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-13-16-ia-lieu-photo';
  end if;
end
$registre$;
