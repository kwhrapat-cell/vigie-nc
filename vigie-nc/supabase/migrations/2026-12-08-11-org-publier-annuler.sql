-- =====================================================================
-- Retour arrière de 2026-12-08-11-org-publier.sql : les espaces ne
-- publient plus sur la carte publique. Les points déjà publiés RESTENT sur
-- la carte jusqu'à leur fin prévue (ce sont des signalements publics) ;
-- seule la trace « qui a publié » (org_publications) est effacée.
-- =====================================================================

drop function if exists org_terminer_publication(uuid, uuid);
drop function if exists org_publications_liste(uuid);
drop function if exists org_publier_officiel(uuid, report_type, double precision, double precision, text, text, int, date, boolean);
drop function if exists org_dans_territoire(uuid, double precision, double precision, int);
drop function if exists org_publications_max_jour();
drop table if exists org_publications;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-11-org-publier';
  end if;
end
$registre$;
