-- Migration 14 : droits d'exécution des fonctions (revue de sécurité du 09/12/2026).
--
-- 1. RÉPARATION : en production, les fonctions appelées par le SERVEUR
--    (routes /api : notifications de danger, annonces, alarme des modérateurs,
--    résumés de l'IA, « avant le départ ») avaient été réservées au rôle
--    « authenticated », hors du code. Le serveur les appelle sans session
--    (rôle anon) : plus aucune notification ne pouvait partir. Elles sont
--    protégées par le secret partagé (ou le code de modérateur) : on rend
--    l'accès à anon, comme le prévoit schema.sql.
-- 2. Les fonctions appelées depuis le navigateur avec un code de modérateur
--    (/moderation, /pro) sont réservées aux sessions (authenticated), comme
--    c'était déjà le cas en production sauf pour les 3 fonctions de /pro
--    ajoutées le 09/12 (maj-pro) : elles s'alignent.
-- 3. org_publications_max_jour : chemin de recherche fixé (alerte Supabase).
--
-- Annulation : 2026-12-09-14-securite-droits-annuler.sql

grant execute on function annonce_destinataires(text, uuid) to anon, authenticated;
grant execute on function ia_temoignages(text, uuid) to anon, authenticated;
grant execute on function ia_enregistrer_resume(text, uuid, text, int, timestamptz) to anon, authenticated;
grant execute on function moderation_alertes_destinataires(text) to anon, authenticated;
grant execute on function moderation_alertes_echecs(text, text[]) to anon, authenticated;
grant execute on function notif_destinataires(text, uuid) to anon, authenticated;
grant execute on function notif_echecs(text, text[]) to anon, authenticated;
grant execute on function notif_fin_destinataires(text, uuid) to anon, authenticated;
grant execute on function trajet_avant_depart(text) to anon, authenticated;
grant execute on function moderation_ia_essai(text) to anon, authenticated;

revoke execute on function moderation_verifier(text) from public, anon;
grant execute on function moderation_verifier(text) to authenticated;
revoke execute on function moderation_liste(text, text) from public, anon;
grant execute on function moderation_liste(text, text) to authenticated;
revoke execute on function moderation_action(text, uuid, text, text) from public, anon;
grant execute on function moderation_action(text, uuid, text, text) to authenticated;
revoke execute on function moderation_chantier(text, uuid, text, date) from public, anon;
grant execute on function moderation_chantier(text, uuid, text, date) to authenticated;
revoke execute on function moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text) from public, anon;
grant execute on function moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text) to authenticated;
revoke execute on function moderation_publications(text) from public, anon;
grant execute on function moderation_publications(text) to authenticated;
revoke execute on function moderation_prolonger(text, uuid, int) from public, anon;
grant execute on function moderation_prolonger(text, uuid, int) to authenticated;
revoke execute on function moderation_alertes_activer(text, text, text, text) from public, anon;
grant execute on function moderation_alertes_activer(text, text, text, text) to authenticated;
revoke execute on function moderation_alertes_etat(text, text) from public, anon;
grant execute on function moderation_alertes_etat(text, text) to authenticated;
revoke execute on function moderation_alertes_desactiver(text, text) from public, anon;
grant execute on function moderation_alertes_desactiver(text, text) to authenticated;
revoke execute on function moderation_statistiques(text) from public, anon;
grant execute on function moderation_statistiques(text) to authenticated;
revoke execute on function moderation_annonce_publier(text, text, text, text, int, boolean) from public, anon;
grant execute on function moderation_annonce_publier(text, text, text, text, int, boolean) to authenticated;
revoke execute on function moderation_annonce_retirer(text, uuid) from public, anon;
grant execute on function moderation_annonce_retirer(text, uuid) to authenticated;
revoke execute on function moderation_annonces(text) from public, anon;
grant execute on function moderation_annonces(text) to authenticated;
revoke execute on function moderation_erreurs(text) from public, anon;
grant execute on function moderation_erreurs(text) to authenticated;
revoke execute on function trajet_supprimer(text) from public, anon;
grant execute on function trajet_supprimer(text) to authenticated;

alter function org_publications_max_jour() set search_path = public;

insert into vigie_migrations (nom) values ('2026-12-09-14-securite-droits')
on conflict (nom) do nothing;
