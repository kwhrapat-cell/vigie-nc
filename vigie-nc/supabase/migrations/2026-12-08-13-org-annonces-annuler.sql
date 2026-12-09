-- =====================================================================
-- Retour arrière de 2026-12-08-13-org-annonces.sql : les espaces ne
-- peuvent plus publier d'annonce. Les annonces déjà publiées restent
-- visibles dans leur territoire jusqu'à leur fin (72 h au plus) ; elles
-- ne sont effacées que par l'annulation de 12.
-- =====================================================================

drop function if exists org_annonce_retirer(uuid, uuid);
drop function if exists org_annonces_liste(uuid);
drop function if exists org_annonce_publier(uuid, text, text, int, boolean);

do $journal$
begin
  if to_regclass('public.org_publications') is not null then
    delete from org_publications where action in ('annonce_publier', 'annonce_retirer');
    alter table org_publications drop constraint if exists org_publications_action_check;
    alter table org_publications add constraint org_publications_action_check
      check (action in ('publier', 'terminer'));
    alter table org_publications drop column if exists annonce_id;
  end if;
end
$journal$;

drop index if exists annonces_organization_idx;
alter table annonces drop constraint if exists annonces_organization_fk;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-13-org-annonces';
  end if;
end
$registre$;
