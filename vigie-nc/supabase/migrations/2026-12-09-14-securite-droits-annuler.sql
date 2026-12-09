-- Annule la migration 14 : remet les droits tels qu'ils étaient en production
-- le 09/12/2026 (fonctions du serveur réservées à authenticated, fonctions
-- de /pro ouvertes à anon).

revoke execute on function annonce_destinataires(text, uuid) from public, anon;
revoke execute on function ia_temoignages(text, uuid) from public, anon;
revoke execute on function ia_enregistrer_resume(text, uuid, text, int, timestamptz) from public, anon;
revoke execute on function moderation_alertes_destinataires(text) from public, anon;
revoke execute on function moderation_alertes_echecs(text, text[]) from public, anon;
revoke execute on function notif_destinataires(text, uuid) from public, anon;
revoke execute on function notif_echecs(text, text[]) from public, anon;
revoke execute on function notif_fin_destinataires(text, uuid) from public, anon;
revoke execute on function trajet_avant_depart(text) from public, anon;
revoke execute on function moderation_ia_essai(text) from public, anon;

grant execute on function moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text) to anon;
grant execute on function moderation_publications(text) to anon;
grant execute on function moderation_prolonger(text, uuid, int) to anon;

alter function org_publications_max_jour() reset search_path;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-09-14-securite-droits';
  end if;
end
$registre$;
