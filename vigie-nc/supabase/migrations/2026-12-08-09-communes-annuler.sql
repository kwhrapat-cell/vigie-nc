-- =====================================================================
-- Retour arrière des scripts 2026-12-08-09-communes-1 à 6 : vide la table
-- des limites des communes et détache les organisations de leur commune
-- (aucune organisation n'est supprimée). Ensuite, si besoin :
-- 2026-12-08-08-territoires-annuler.sql.
-- =====================================================================

do $annuler$
begin
  if to_regclass('public.communes_nc') is not null then
    update organizations set commune_code = null where commune_code is not null;
    delete from communes_nc;
  end if;
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom like '2026-12-08-09-communes-%';
  end if;
end
$annuler$;
