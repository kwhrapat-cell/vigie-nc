-- =====================================================================
-- Retour arrière de 2026-12-08-07-membres-lisibles.sql : retire la
-- fonction org_membres (aucune donnée n'est touchée).
-- =====================================================================

drop function if exists org_membres(uuid);

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-07-membres-lisibles';
  end if;
end
$registre$;
