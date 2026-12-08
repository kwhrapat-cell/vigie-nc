-- =====================================================================
-- RETOUR ARRIÈRE de 2026-12-08-02-organisations.sql
--
-- ATTENTION : efface les organisations, leurs membres, invitations et
-- abonnements (toutes les données de ces tables). Ne touche à rien de
-- l'appli publique (signalements, votes, alertes…).
-- Ré-exécutable : ne fait rien si la migration n'est pas passée.
-- =====================================================================

do $annuler$
begin
  -- Garde-fou : on ne retire que les NOUVELLES tables (colonne « nom »),
  -- jamais celles de l'ancien système si elles étaient encore là.
  if to_regclass('public.organizations') is not null
     and not exists (select 1 from information_schema.columns
                     where table_schema = 'public' and table_name = 'organizations'
                       and column_name = 'nom') then
    raise exception 'pas_les_nouvelles_tables'
      using hint = 'Les tables présentes sont celles de l''ancien système : rien n''est retiré.';
  end if;

  drop table if exists subscriptions;
  drop table if exists invitations;
  drop table if exists memberships;
  drop table if exists organizations;

  drop function if exists org_membre_pas_anonyme();
  drop function if exists org_maj_updated_at();

  drop type if exists org_role;

  -- Le registre vigie_migrations reste (il servira aux migrations suivantes).
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-02-organisations';
  end if;
end
$annuler$;
