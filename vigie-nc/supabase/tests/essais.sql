-- =====================================================================
-- Essais de schema.sql : identité anonyme, votes, SOS, photos, droits,
-- type « feu », chiffres d'utilisation, annonces générales, chantiers,
-- témoignages et résumé automatique (IA), point route (mode conduite),
-- erreurs des téléphones, trajet favori (réglage, point sur le trajet,
-- alertes pendant le trajet, avant le départ, « tout est calme », fin
-- d'alerte du trajet et de la zone, itinéraire, mémoire des inondations),
-- historique de la modération (effacer un essai), appareils de l'équipe,
-- périmètre d'une commune (agent, annonces de la commune), Vigie NC Pro
-- (point officiel publié par une commune).
-- À lancer APRÈS schema.sql. Chaque essai qui échoue arrête tout avec un
-- message « Ex échec : … ». Rien n'est envoyé : l'adresse d'envoi des
-- alertes est retirée pendant l'essai.
-- Sur le vrai projet : seulement à l'intérieur d'une transaction annulée
-- à la fin (les données d'essai ne doivent pas rester).
-- =====================================================================
do $essais$
declare
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_d uuid := gen_random_uuid();
  v_r jsonb;
  v_id uuid;
  v_id2 uuid;
  v_id3 uuid;
  v_n int;
  v_t timestamptz;
  -- Mont-Dore ; 0,009° de latitude ≈ 1 km, 0,09° ≈ 10 km
  lat0 constant double precision := -22.2700;
  lng0 constant double precision := 166.5800;
  sig_creer constant text := 'creer_signalement_v3(report_type, double precision, double precision, text, text, text, text)';
  code_essai constant text := 'code-essai-statistiques-0000';
  v_stats jsonb;
  v_e uuid := gen_random_uuid();
  code_annonce constant text := 'code-essai-annonces-00000000';
  v_annonce uuid;
  v_secret text;
  v_f uuid := gen_random_uuid();
  v_g uuid := gen_random_uuid();
  v_chantier uuid;
  code_chantier constant text := 'code-essai-chantiers-000000000';
  v_h uuid := gen_random_uuid();
  v_i uuid := gen_random_uuid();
  v_j uuid := gen_random_uuid();
  v_ia uuid;
  v_id_n int;
  v_version timestamptz;
  code_ia constant text := 'code-essai-resume-ia-000000000';
  v_k uuid := gen_random_uuid();
  v_l uuid := gen_random_uuid();
  sig_point_route constant text := 'ia_point_route_preparer(uuid[])';
  sig_photo constant text := 'ia_photo_autoriser()';
  v_ph uuid := gen_random_uuid();
  v_ph2 uuid := gen_random_uuid();
  code_erreurs constant text := 'code-essai-erreurs-0000000000';
  -- Trajet favori : ligne près de Bourail (≈ 9 km), sans autre essai autour
  ligne_trajet constant jsonb := '[[-21.60, 165.45], [-21.54, 165.51]]';
  ep_trajet constant text := 'https://fcm.googleapis.com/fcm/send/essai-trajet-1';
  ep_trajet2 constant text := 'https://fcm.googleapis.com/fcm/send/essai-trajet-2';
  ep_trajet3 constant text := 'https://fcm.googleapis.com/fcm/send/essai-trajet-3';
  code_trajet constant text := 'code-essai-trajet-00000000000';
  ep_trajet4 constant text := 'https://fcm.googleapis.com/fcm/send/essai-trajet-4';
  ep_zone constant text := 'https://fcm.googleapis.com/fcm/send/essai-zone-la-foa';
  v_q uuid := gen_random_uuid();
  v_s uuid := gen_random_uuid();
  v_t2 uuid := gen_random_uuid();
  v_t3 uuid := gen_random_uuid();
  v_t4 uuid := gen_random_uuid();
  v_accident uuid;
  v_inond uuid;
  v_cas record;
  v_m uuid := gen_random_uuid();
  v_o uuid := gen_random_uuid();
  v_p uuid := gen_random_uuid();
  v_danger uuid;
  v_travaux uuid;
  v_dans_10_min text := left((timezone('Pacific/Noumea', now()) + interval '10 minutes')::time::text, 5);
  v_dans_5_h text := left((timezone('Pacific/Noumea', now()) + interval '5 hours')::time::text, 5);
  v_u uuid := gen_random_uuid();
  v_u2 uuid := gen_random_uuid();
  v_eq uuid := gen_random_uuid();
  v_cle text;
  code_historique constant text := 'code-essai-historique-00000000';
  code_equipe constant text := 'code-essai-equipe-000000000000';
  -- Périmètre d'une commune (E45)
  code_agent constant text := 'code-essai-agent-commune-0000';
  code_national constant text := 'code-essai-national-000000000';
  v_dedans uuid;
  v_dehors uuid;
  v_ann_c uuid;
  v_ann_n uuid;
begin
  delete from vigie_config where cle in ('notif_url', 'securite_url', 'ia_url');
  insert into vigie_config (cle, valeur) values ('photo_host', 'essai.supabase.co')
  on conflict (cle) do update set valeur = excluded.valeur;
  delete from vigie_config where cle = 'photos_jours';

  -- E1 : sans session, écrire est refusé
  perform set_config('request.jwt.claims', '', true);
  begin
    perform creer_signalement_v3('inondation', lat0, lng0);
    raise exception 'E1 échec : écriture acceptée sans session';
  exception when others then
    if sqlerrm not like '%connexion_requise%' then raise exception 'E1 échec : %', sqlerrm; end if;
  end;

  -- E2 : la session A crée une inondation
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('inondation', lat0, lng0, null, 'Radier inondé', 'eleve', 'Essai');
  if v_r->>'resultat' is distinct from 'cree' then raise exception 'E2 échec : %', v_r; end if;
  v_id := (v_r->>'id')::uuid;

  -- E3 : un 2e signalement de A dans la minute est refusé
  begin
    perform creer_signalement_v3('travaux', lat0 + 0.05, lng0);
    raise exception 'E3 échec : limite par minute non appliquée';
  exception when others then
    if sqlerrm not like '%rate_limit%' then raise exception 'E3 échec : %', sqlerrm; end if;
  end;

  -- E4 : le SOS n'est pas un signalement
  perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
  begin
    perform creer_signalement_v3('sos', lat0, lng0);
    raise exception 'E4 échec : SOS publié';
  exception when others then
    if sqlerrm not like '%type_invalide%' then raise exception 'E4 échec : %', sqlerrm; end if;
  end;

  -- E5 : une photo venant d'un autre site est refusée
  begin
    perform creer_signalement_v3('travaux', lat0, lng0 + 0.05,
      'https://pirate.example/storage/v1/object/public/report-photos/x.jpg');
    raise exception 'E5 échec : photo d''un autre site acceptée';
  exception when others then
    if sqlerrm not like '%photo_invalide%' then raise exception 'E5 échec : %', sqlerrm; end if;
  end;

  -- E6 : une photo de notre projet est acceptée (B, travaux)
  v_r := creer_signalement_v3('travaux', lat0 + 0.02, lng0 + 0.02,
    'https://essai.supabase.co/storage/v1/object/public/report-photos/abc-123.jpg');
  if v_r->>'resultat' is distinct from 'cree' then raise exception 'E6 échec : %', v_r; end if;
  v_id2 := (v_r->>'id')::uuid;

  -- E7 : un seul « terminé » ne retire pas un danger
  v_r := voter_signalement_v3(v_id, 'termine', lat0 + 0.009, lng0);
  if v_r->>'resultat' is distinct from 'conteste' or (v_r->>'resolu')::boolean then
    raise exception 'E7 échec : %', v_r;
  end if;

  -- E8 : voter sans position est refusé
  perform set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);
  begin
    perform voter_signalement_v3(v_id, 'termine');
    raise exception 'E8 échec : vote sans position accepté';
  exception when others then
    if sqlerrm not like '%position_requise%' then raise exception 'E8 échec : %', sqlerrm; end if;
  end;

  -- E9 : voter à 10 km est refusé
  begin
    perform voter_signalement_v3(v_id, 'termine', lat0 + 0.09, lng0);
    raise exception 'E9 échec : vote à 10 km accepté';
  exception when others then
    if sqlerrm not like '%trop_loin%' then raise exception 'E9 échec : %', sqlerrm; end if;
  end;

  -- E10 : un 2e « terminé » sur place retire le danger
  v_r := voter_signalement_v3(v_id, 'termine', lat0, lng0);
  if v_r->>'resultat' is distinct from 'resolu' then raise exception 'E10 échec : %', v_r; end if;

  -- E11 : un signalement vérifié ne se retire que par la modération
  perform set_config('request.jwt.claims', json_build_object('sub', v_d, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('route_coupee', lat0 - 0.03, lng0);
  v_id3 := (v_r->>'id')::uuid;
  update reports set source_officielle = 'Mairie (essai)' where id = v_id3;
  perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
  v_r := voter_signalement_v3(v_id3, 'termine', lat0 - 0.03, lng0);
  if v_r->>'resultat' is distinct from 'verifie' then raise exception 'E11 échec (B) : %', v_r; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);
  v_r := voter_signalement_v3(v_id3, 'termine', lat0 - 0.03, lng0);
  if v_r->>'resultat' is distinct from 'verifie' then raise exception 'E11 échec (C) : %', v_r; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_d, 'role', 'authenticated')::text, true);
  v_r := voter_signalement_v3(v_id3, 'termine');
  if v_r->>'resultat' is distinct from 'verifie' or (v_r->>'resolu')::boolean then
    raise exception 'E11 échec (auteur) : %', v_r;
  end if;

  -- E12 : sans session, la carte se lit, sans « mes signalements »
  perform set_config('request.jwt.claims', '', true);
  select count(*) into v_n from signalements_proches_v3(lat0, lng0, 20000) s where s.est_auteur;
  if v_n <> 0 then raise exception 'E12 échec : est_auteur sans session'; end if;
  select count(*) into v_n from signalements_proches_v3(lat0, lng0, 20000) s where s.id in (v_id2, v_id3);
  if v_n <> 2 then raise exception 'E12 échec : % signalement(s) actif(s) sur 2', v_n; end if;
  select count(*) into v_n from signalements_proches_v3(lat0, lng0, 20000) s where s.id = v_id;
  if v_n <> 0 then raise exception 'E12 échec : signalement retiré encore affiché'; end if;

  -- E13 : avec sa session, D reconnaît son signalement
  perform set_config('request.jwt.claims', json_build_object('sub', v_d, 'role', 'authenticated')::text, true);
  select count(*) into v_n from signalements_proches_v3(lat0, lng0, 20000) s where s.est_auteur and s.id = v_id3;
  if v_n <> 1 then raise exception 'E13 échec : est_auteur absent'; end if;

  -- E14 : droits
  if has_table_privilege('anon', 'public.reports', 'select')
     or has_table_privilege('authenticated', 'public.reports', 'select') then
    raise exception 'E14 échec : table reports lisible directement';
  end if;
  if has_function_privilege('anon', sig_creer, 'execute') then
    raise exception 'E14 échec : anon peut écrire';
  end if;
  if not has_function_privilege('authenticated', sig_creer, 'execute') then
    raise exception 'E14 échec : une session ne peut pas écrire';
  end if;
  if not has_function_privilege('anon', 'signalements_proches_v3(double precision, double precision, integer)', 'execute') then
    raise exception 'E14 échec : la carte ne se lit pas sans session';
  end if;
  if to_regprocedure('creer_signalement(report_type, double precision, double precision, text, text, text, text, text)') is not null
     or to_regprocedure('voter_signalement(uuid, text, text)') is not null then
    raise exception 'E14 échec : anciennes fonctions (p_device_id) encore présentes';
  end if;
  if not has_table_privilege('anon', 'public.vigie_signal', 'select') then
    raise exception 'E14 échec : vigie_signal illisible (temps réel)';
  end if;
  if has_function_privilege('anon', 'photos_a_supprimer(integer)', 'execute') then
    raise exception 'E14 échec : photos_a_supprimer appelable sans clé serveur';
  end if;
  -- Le serveur (routes /api) appelle sans session : ces fonctions protégées
  -- par le secret doivent rester ouvertes à anon (panne du 09/12/2026).
  if not (has_function_privilege('anon', 'notif_destinataires(text, uuid)', 'execute')
          and has_function_privilege('anon', 'notif_fin_destinataires(text, uuid)', 'execute')
          and has_function_privilege('anon', 'notif_echecs(text, text[])', 'execute')
          and has_function_privilege('anon', 'annonce_destinataires(text, uuid)', 'execute')
          and has_function_privilege('anon', 'moderation_alertes_destinataires(text)', 'execute')
          and has_function_privilege('anon', 'ia_temoignages(text, uuid)', 'execute')
          and has_function_privilege('anon', 'moderation_ia_essai(text)', 'execute')) then
    raise exception 'E14 échec : le serveur ne peut plus envoyer les notifications';
  end if;
  -- Les écrans de modération passent par une session.
  if has_function_privilege('anon', 'moderation_verifier(text)', 'execute')
     or has_function_privilege('anon', 'moderation_prolonger(text, uuid, int)', 'execute')
     or has_function_privilege('anon', 'moderation_publications(text)', 'execute') then
    raise exception 'E14 échec : modération appelable sans session';
  end if;

  -- E15 : le temps réel a reçu des signaux (sans contenu)
  select count(*) into v_n from vigie_signal where created_at >= now();
  if v_n = 0 then raise exception 'E15 échec : aucun signal temps réel'; end if;

  -- E16 : un mauvais code de modération répond tout de suite
  v_t := clock_timestamp();
  begin
    perform moderation_verifier('mauvais-code-de-test-0000');
    raise exception 'E16 échec : code accepté';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E16 échec : %', sqlerrm; end if;
  end;
  if clock_timestamp() - v_t > interval '200 milliseconds' then
    raise exception 'E16 échec : attente sur un mauvais code';
  end if;

  -- E17 : durée de conservation des photos
  if vigie_photos_jours() <> 7 then raise exception 'E17 échec : % jours par défaut', vigie_photos_jours(); end if;
  insert into vigie_config (cle, valeur) values ('photos_jours', '30');
  if vigie_photos_jours() <> 30 then raise exception 'E17 échec : réglage 30 ignoré'; end if;
  update vigie_config set valeur = '999' where cle = 'photos_jours';
  if vigie_photos_jours() <> 90 then raise exception 'E17 échec : plafond de 90 jours'; end if;
  update vigie_config set valeur = 'abc' where cle = 'photos_jours';
  if vigie_photos_jours() <> 7 then raise exception 'E17 échec : valeur invalide'; end if;
  delete from vigie_config where cle = 'photos_jours';

  -- E18 : une photo effacée perd son lien
  perform photos_supprimees(array['abc-123.jpg']);
  if (select photo_url from reports where id = v_id2) is not null then
    raise exception 'E18 échec : lien de photo effacée toujours là';
  end if;

  -- E19 : la purge de nuit tourne
  perform vigie_purger_donnees_appareil();

  -- E20 : santé
  if (vigie_sante()->>'ok')::boolean is not true then raise exception 'E20 échec : santé'; end if;

  -- E21 : le type « feu » est un danger, avec sa durée et son rayon.
  -- (Dans un essai à blanc sur la vraie base, schema.sql et ces essais
  -- tournent dans la même transaction : une valeur d'enum toute neuve n'y
  -- est pas encore utilisable. L'essai est alors sauté.)
  begin
    if not vigie_est_danger('feu') then raise exception 'E21 échec : le feu n''est pas un danger'; end if;
    if vigie_duree_vie('feu') <> interval '4 hours' then raise exception 'E21 échec : durée %', vigie_duree_vie('feu'); end if;
    if vigie_rayon_fusion_m('feu') <> 1500 then raise exception 'E21 échec : rayon %', vigie_rayon_fusion_m('feu'); end if;
    perform set_config('request.jwt.claims', json_build_object('sub', v_e, 'role', 'authenticated')::text, true);
    v_r := creer_signalement_v3('feu', lat0 + 0.04, lng0 - 0.04, null, null, null, 'Essai feu');
    if v_r->>'resultat' is distinct from 'cree' then raise exception 'E21 échec : %', v_r; end if;
  exception when others then
    if sqlerrm like '%unsafe use of new value%' then
      raise notice 'E21 sauté : valeur « feu » ajoutée dans cette même transaction';
    else
      raise;
    end if;
  end;

  -- E22 : comptage des appareils actifs
  perform set_config('request.jwt.claims', '', true);
  perform vigie_presence('affiche');  -- sans session : rien n'est compté
  if exists (select 1 from vigie_sources_jour where jour = vigie_jour_local() and source = 'affiche') then
    raise exception 'E22 échec : comptage sans session';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  perform vigie_presence('affiche');
  perform vigie_presence('affiche');  -- 2e appel dans la minute : ignoré
  perform set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
  perform vigie_presence('Pas Valide !');  -- provenance invalide : « direct »
  select coalesce(sum(nouveaux), 0) into v_n from vigie_sources_jour
   where jour = vigie_jour_local() and source = 'affiche';
  if v_n <> 1 then raise exception 'E22 échec : % nouveau(x) « affiche » au lieu de 1', v_n; end if;
  if exists (select 1 from vigie_sources_jour where source <> 'affiche' and source <> 'direct'
               and jour = vigie_jour_local()) then
    raise exception 'E22 échec : provenance invalide enregistrée';
  end if;
  select count(*) into v_n from vigie_activite where jour = vigie_jour_local();
  if v_n < 2 then raise exception 'E22 échec : % appareil(s) actif(s)', v_n; end if;

  -- E23 : les chiffres ne se lisent qu'avec un code de modérateur
  begin
    perform moderation_statistiques('mauvais-code-de-test-0000');
    raise exception 'E23 échec : chiffres lus sans code';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E23 échec : %', sqlerrm; end if;
  end;
  perform vigie_ajouter_moderateur('Essai chiffres', code_essai);
  v_stats := moderation_statistiques(code_essai);
  if (v_stats->>'maintenant')::int < 2 or (v_stats->>'aujourdhui')::int < 2 then
    raise exception 'E23 échec : %', v_stats;
  end if;
  if jsonb_array_length(v_stats->'courbe') <> 30 then
    raise exception 'E23 échec : courbe de % jours', jsonb_array_length(v_stats->'courbe');
  end if;
  if not (v_stats->'sources' @> '[{"source": "affiche"}]'::jsonb) then
    raise exception 'E23 échec : provenance absente %', v_stats->'sources';
  end if;
  delete from moderateurs where nom = 'Essai chiffres';

  -- E24 : droits et purge des chiffres d'utilisation
  if has_table_privilege('anon', 'public.vigie_activite', 'select')
     or has_table_privilege('authenticated', 'public.vigie_activite', 'select')
     or has_table_privilege('authenticated', 'public.vigie_stats_jour', 'select') then
    raise exception 'E24 échec : chiffres lisibles directement';
  end if;
  if has_function_privilege('anon', 'vigie_presence(text)', 'execute') then
    raise exception 'E24 échec : comptage sans session possible';
  end if;
  if not has_function_privilege('authenticated', 'vigie_presence(text)', 'execute') then
    raise exception 'E24 échec : une session ne peut pas être comptée';
  end if;
  insert into vigie_activite (cle, jour, derniere_vue)
  values ('essai-ancien', vigie_jour_local() - 40, now() - interval '40 days');
  perform vigie_purger_donnees_appareil();
  if exists (select 1 from vigie_activite where cle = 'essai-ancien') then
    raise exception 'E24 échec : détail de plus de 35 jours non effacé';
  end if;
  if coalesce((select actifs from vigie_stats_jour where jour = vigie_jour_local() - 40), 0) < 1 then
    raise exception 'E24 échec : total du jour non gardé';
  end if;

  -- E25 : annonce générale — code obligatoire, contenu contrôlé
  begin
    perform moderation_annonce_publier('mauvais-code-de-test-0000', 'info', 'Essai sans code valide');
    raise exception 'E25 échec : annonce publiée sans code';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E25 échec : %', sqlerrm; end if;
  end;
  perform vigie_ajouter_moderateur('Essai annonces', code_annonce);
  begin
    perform moderation_annonce_publier(code_annonce, 'alerte', 'Niveau qui n''existe pas');
    raise exception 'E25 échec : niveau inconnu accepté';
  exception when others then
    if sqlerrm not like '%annonce_niveau_invalide%' then raise exception 'E25 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_annonce_publier(code_annonce, 'info', E'  court \n ');
    raise exception 'E25 échec : texte trop court accepté';
  exception when others then
    if sqlerrm not like '%annonce_trop_courte%' then raise exception 'E25 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_annonce_publier(code_annonce, 'info', repeat('x', 281));
    raise exception 'E25 échec : texte trop long accepté';
  exception when others then
    if sqlerrm not like '%annonce_trop_longue%' then raise exception 'E25 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_annonce_publier(code_annonce, 'info', 'Durée beaucoup trop longue', null, 100);
    raise exception 'E25 échec : durée de 100 h acceptée';
  exception when others then
    if sqlerrm not like '%annonce_duree_invalide%' then raise exception 'E25 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_annonce_publier(code_annonce, 'info', 'Une simple info ne sonne pas', null, 6, true);
    raise exception 'E25 échec : notification acceptée pour une simple info';
  exception when others then
    if sqlerrm not like '%annonce_notif_info%' then raise exception 'E25 échec : %', sqlerrm; end if;
  end;

  -- E26 : publiée, elle est visible par tous ; retirée, elle disparaît
  select count(*) into v_n from vigie_annonce_signal;
  v_r := moderation_annonce_publier(code_annonce, 'vigilance',
           E'Essai : RT1 coupée\u0007 à Boulouparis,\n\n\n\nprudence.', ' Sécurité civile ', 6, false);
  v_annonce := (v_r->>'id')::uuid;
  if v_annonce is null then raise exception 'E26 échec : %', v_r; end if;
  if (select texte from annonces where id = v_annonce) <> E'Essai : RT1 coupée  à Boulouparis,\n\nprudence.'
     or (select source from annonces where id = v_annonce) <> 'Sécurité civile' then
    raise exception 'E26 échec : texte mal nettoyé « % »', (select texte from annonces where id = v_annonce);
  end if;
  if not (annonces_actives() @> jsonb_build_array(jsonb_build_object('id', v_annonce, 'niveau', 'vigilance'))) then
    raise exception 'E26 échec : annonce absente des annonces en cours';
  end if;
  if annonces_actives()::text like '%Essai annonces%' then
    raise exception 'E26 échec : le nom du modérateur est visible';
  end if;
  if (select count(*) from vigie_annonce_signal) <= v_n then
    raise exception 'E26 échec : pas de signal temps réel';
  end if;
  if not exists (select 1 from moderation_journal where action = 'annonce_publier' and detail = v_annonce::text
                   and moderateur = 'Essai annonces') then
    raise exception 'E26 échec : publication non notée dans le journal';
  end if;
  if not ((moderation_annonces(code_annonce)->'annonces')
          @> jsonb_build_array(jsonb_build_object('id', v_annonce, 'auteur', 'Essai annonces', 'actif', true))) then
    raise exception 'E26 échec : liste de modération %', moderation_annonces(code_annonce);
  end if;
  perform moderation_annonce_retirer(code_annonce, v_annonce);
  if annonces_actives() @> jsonb_build_array(jsonb_build_object('id', v_annonce)) then
    raise exception 'E26 échec : annonce retirée encore visible';
  end if;
  update annonces set expires_at = now() - interval '1 minute', retiree_at = null where id = v_annonce;
  if annonces_actives() @> jsonb_build_array(jsonb_build_object('id', v_annonce)) then
    raise exception 'E26 échec : annonce expirée encore visible';
  end if;

  -- E27 : notification à tous (une seule fois, 3 par 24 h), droits
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_secret is null then
    v_secret := 'secret-essai-annonces-0000000000000000';
    insert into vigie_config (cle, valeur) values ('notif_secret', v_secret);
  end if;
  insert into push_abonnements (endpoint, p256dh, auth, lat, lng, rayon_km)
  values ('https://fcm.googleapis.com/fcm/send/essai-annonce-loin', 'cle', 'auth', -20.70, 164.90, 3);
  v_r := moderation_annonce_publier(code_annonce, 'urgence', 'Essai : cyclone, restez chez vous.', null, 12, true);
  v_annonce := (v_r->>'id')::uuid;
  begin
    perform annonce_destinataires('mauvais-secret', v_annonce);
    raise exception 'E27 échec : destinataires remis sans secret';
  exception when others then
    if sqlerrm not like '%secret_invalide%' then raise exception 'E27 échec : %', sqlerrm; end if;
  end;
  v_r := annonce_destinataires(v_secret, v_annonce);
  if not ((v_r->'abonnements') @> '[{"endpoint": "https://fcm.googleapis.com/fcm/send/essai-annonce-loin"}]'::jsonb) then
    raise exception 'E27 échec : un abonné loin (Koumac) ne reçoit pas l''annonce : %', v_r;
  end if;
  if jsonb_array_length(annonce_destinataires(v_secret, v_annonce)->'abonnements') <> 0 then
    raise exception 'E27 échec : annonce envoyée deux fois';
  end if;
  perform moderation_annonce_publier(code_annonce, 'urgence', 'Essai : deuxième notification.', null, 1, true);
  perform moderation_annonce_publier(code_annonce, 'vigilance', 'Essai : troisième notification.', null, 1, true);
  begin
    perform moderation_annonce_publier(code_annonce, 'urgence', 'Essai : quatrième notification.', null, 1, true);
    raise exception 'E27 échec : 4e notification en 24 h acceptée';
  exception when others then
    if sqlerrm not like '%trop_de_notifications%' then raise exception 'E27 échec : %', sqlerrm; end if;
  end;
  if has_table_privilege('anon', 'public.annonces', 'select')
     or has_table_privilege('authenticated', 'public.annonces', 'insert')
     or has_table_privilege('anon', 'public.vigie_annonce_signal', 'insert') then
    raise exception 'E27 échec : table des annonces accessible directement';
  end if;
  if not has_function_privilege('anon', 'annonces_actives()', 'execute')
     or not has_table_privilege('anon', 'public.vigie_annonce_signal', 'select') then
    raise exception 'E27 échec : les annonces ne sont pas lisibles par tous';
  end if;
  delete from annonces where texte like 'Essai%';
  delete from push_abonnements where endpoint like '%essai-annonce%';
  delete from moderateurs where nom = 'Essai annonces';

  -- E28 : chantier de longue durée (travaux seulement, fin à 6 mois au plus)
  perform set_config('request.jwt.claims', json_build_object('sub', v_f, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('travaux', lat0 - 0.03, lng0, null, 'Essai chantier', null, 'Essai');
  if v_r->>'resultat' is distinct from 'cree' then raise exception 'E28 échec : %', v_r; end if;
  v_chantier := (v_r->>'id')::uuid;
  perform vigie_ajouter_moderateur('Essai chantiers', code_chantier);
  begin
    perform moderation_chantier('mauvais-code-de-test-0000', v_chantier, 'Mairie', vigie_jour_local() + 30);
    raise exception 'E28 échec : chantier fixé sans code';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E28 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_chantier(code_chantier, v_id, 'Mairie', vigie_jour_local() + 30);
    raise exception 'E28 échec : date de fin acceptée pour une inondation';
  exception when others then
    if sqlerrm not like '%chantier_type_invalide%' then raise exception 'E28 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_chantier(code_chantier, v_chantier, '   ', vigie_jour_local() + 30);
    raise exception 'E28 échec : chantier sans source accepté';
  exception when others then
    if sqlerrm not like '%source_manquante%' then raise exception 'E28 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_chantier(code_chantier, v_chantier, 'Mairie', vigie_jour_local() - 1);
    raise exception 'E28 échec : date de fin passée acceptée';
  exception when others then
    if sqlerrm not like '%chantier_date_invalide%' then raise exception 'E28 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_chantier(code_chantier, v_chantier, 'Mairie', vigie_jour_local() + vigie_chantier_jours_max() + 1);
    raise exception 'E28 échec : date de fin à plus de 6 mois acceptée';
  exception when others then
    if sqlerrm not like '%chantier_date_invalide%' then raise exception 'E28 échec : %', sqlerrm; end if;
  end;
  perform moderation_chantier(code_chantier, v_chantier, ' Province Sud ', vigie_jour_local() + 60);
  select expires_at into v_t from reports where id = v_chantier;
  if v_t is distinct from ((vigie_jour_local() + 61)::timestamp at time zone 'Pacific/Noumea') then
    raise exception 'E28 échec : fin du chantier à %', v_t;
  end if;
  if not exists (select 1 from signalements_proches_v3(lat0, lng0, 20000) s
                 where s.id = v_chantier and s.fin_annoncee = vigie_jour_local() + 60
                   and s.source_officielle = 'Province Sud') then
    raise exception 'E28 échec : chantier absent de la carte ou sans date de fin';
  end if;
  if not exists (select 1 from signalement_detail_v3(v_chantier) s where s.fin_annoncee = vigie_jour_local() + 60) then
    raise exception 'E28 échec : date de fin absente de la fiche';
  end if;
  if not (moderation_liste(code_chantier, 'travaux') @> jsonb_build_array(jsonb_build_object('id', v_chantier))) then
    raise exception 'E28 échec : chantier absent de l''onglet Travaux';
  end if;
  if not exists (select 1 from moderation_journal where report_id = v_chantier and action = 'chantier'
                 and detail like 'Province Sud · jusqu''au %') then
    raise exception 'E28 échec : chantier non noté dans le journal';
  end if;

  -- E29 : « C'est terminé » ne l'efface pas (il remonte à la modération) ;
  -- « Retirer vérifié » en refait un signalement ordinaire ; un chantier
  -- retiré peut être remis
  perform set_config('request.jwt.claims', json_build_object('sub', v_g, 'role', 'authenticated')::text, true);
  v_r := voter_signalement_v3(v_chantier, 'termine', lat0 - 0.03, lng0);
  if v_r->>'resultat' is distinct from 'verifie' or (v_r->>'resolu')::boolean then
    raise exception 'E29 échec : vote %', v_r;
  end if;
  if not (moderation_liste(code_chantier, 'signales') @> jsonb_build_array(jsonb_build_object('id', v_chantier))) then
    raise exception 'E29 échec : chantier contesté absent de l''onglet Signalés';
  end if;
  perform moderation_action(code_chantier, v_chantier, 'deverifier');
  select expires_at into v_t from reports where id = v_chantier;
  if v_t > now() + vigie_duree_vie('travaux') + interval '1 minute'
     or (select fin_annoncee from reports where id = v_chantier) is not null then
    raise exception 'E29 échec : chantier gardé après « Retirer vérifié » (fin %)', v_t;
  end if;
  perform moderation_action(code_chantier, v_chantier, 'retirer');
  perform moderation_chantier(code_chantier, v_chantier, 'Mairie', vigie_jour_local());
  if not exists (select 1 from signalements_proches_v3(lat0, lng0, 20000) s where s.id = v_chantier) then
    raise exception 'E29 échec : chantier remis absent de la carte';
  end if;
  if not has_function_privilege('authenticated', 'moderation_chantier(text, uuid, text, date)', 'execute') then
    raise exception 'E29 échec : la modération ne peut pas appeler moderation_chantier';
  end if;
  delete from moderateurs where nom = 'Essai chantiers';

  -- E30 : le texte d'un doublon n'est plus perdu (témoignages privés)
  perform set_config('request.jwt.claims', json_build_object('sub', v_h, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('inondation', lat0 - 0.06, lng0 + 0.06, null,
           'Radier de la Coulée sous l''eau', 'moyen', 'Essai IA');
  if v_r->>'resultat' is distinct from 'cree' then raise exception 'E30 échec : %', v_r; end if;
  v_ia := (v_r->>'id')::uuid;
  perform set_config('request.jwt.claims', json_build_object('sub', v_i, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('inondation', lat0 - 0.0605, lng0 + 0.0605, null,
           'Environ 30 cm d''eau, les petites voitures font demi-tour', 'eleve');
  if v_r->>'resultat' is distinct from 'fusionne' or (v_r->>'id')::uuid <> v_ia then
    raise exception 'E30 échec : %', v_r;
  end if;
  select count(*) into v_n from report_temoignages where report_id = v_ia;
  if v_n <> 2 then raise exception 'E30 échec : % témoignage(s) au lieu de 2', v_n; end if;
  if (select description from reports where id = v_ia) <> 'Radier de la Coulée sous l''eau' then
    raise exception 'E30 échec : la description publique a changé';
  end if;
  -- la même personne qui réécrit remplace son témoignage (pas de doublon)
  v_r := creer_signalement_v3('inondation', lat0 - 0.0605, lng0 + 0.0605, null, 'Ça monte encore, environ 40 cm');
  select count(*) into v_n from report_temoignages where report_id = v_ia;
  if v_n <> 2 or not exists (select 1 from report_temoignages where report_id = v_ia and texte like 'Ça monte encore%') then
    raise exception 'E30 échec : témoignage non remplacé (% ligne(s))', v_n;
  end if;
  if has_table_privilege('anon', 'public.report_temoignages', 'select')
     or has_table_privilege('authenticated', 'public.report_temoignages', 'select')
     or has_table_privilege('authenticated', 'public.vigie_ia_appels', 'select') then
    raise exception 'E30 échec : témoignages ou appels lisibles directement';
  end if;
  if has_function_privilege('anon', 'vigie_demander_resume(uuid)', 'execute')
     or has_function_privilege('authenticated', 'vigie_demander_resume(uuid)', 'execute') then
    raise exception 'E30 échec : demande de résumé appelable depuis l''appli';
  end if;

  -- E31 : le serveur lit les témoignages et écrit le résumé, avec le secret
  -- (dans ces essais tout se passe dans la même transaction, à la même
  -- heure : on vieillit les témoignages pour simuler des envois successifs)
  update report_temoignages set created_at = now() - interval '10 minutes' where report_id = v_ia;
  begin
    perform ia_temoignages('mauvais-secret', v_ia);
    raise exception 'E31 échec : témoignages lus sans secret';
  exception when others then
    if sqlerrm not like '%secret_invalide%' then raise exception 'E31 échec : %', sqlerrm; end if;
  end;
  v_r := ia_temoignages(v_secret, v_ia);
  if (v_r->>'nb')::int <> 2 or jsonb_array_length(v_r->'temoignages') <> 2
     or v_r->'report'->>'type' <> 'inondation' or v_r->'report'->>'lieu' <> 'Essai IA'
     or (v_r->'temoignages'->0->>'minutes')::int <> 10 then
    raise exception 'E31 échec : %', v_r;
  end if;
  if v_r::text like '%' || vigie_device_key('auth:' || v_i::text) || '%' then
    raise exception 'E31 échec : empreinte de session transmise au serveur';
  end if;
  v_version := (v_r->>'version')::timestamptz;
  begin
    perform ia_enregistrer_resume('mauvais-secret', v_ia, 'Résumé écrit sans le secret.', 2, v_version);
    raise exception 'E31 échec : résumé enregistré sans secret';
  exception when others then
    if sqlerrm not like '%secret_invalide%' then raise exception 'E31 échec : %', sqlerrm; end if;
  end;
  v_r := ia_enregistrer_resume(v_secret, v_ia, E'Radier de la Coulée inondé,\n  environ 40 cm d''eau.', 2, v_version);
  if not (v_r->>'enregistre')::boolean or (v_r->>'nouveaux')::boolean then raise exception 'E31 échec : %', v_r; end if;
  if not exists (select 1 from signalements_proches_v3(lat0, lng0, 20000) s
                 where s.id = v_ia and s.resume_ia = 'Radier de la Coulée inondé, environ 40 cm d''eau.'
                   and s.resume_ia_nb = 2) then
    raise exception 'E31 échec : résumé absent de la carte (« % »)', (select resume_ia from reports where id = v_ia);
  end if;
  if not exists (select 1 from signalement_detail_v3(v_ia) s where s.resume_ia_nb = 2) then
    raise exception 'E31 échec : résumé absent de la fiche';
  end if;
  -- un résumé en retard (version plus ancienne) n'écrase pas le plus récent
  v_r := ia_enregistrer_resume(v_secret, v_ia, 'Ancien résumé arrivé en retard.', 2, v_version - interval '1 minute');
  if (v_r->>'enregistre')::boolean or (select resume_ia from reports where id = v_ia) like 'Ancien%' then
    raise exception 'E31 échec : résumé plus ancien enregistré';
  end if;
  -- un 3e témoignage arrive pendant le passage du serveur : « nouveaux »
  perform set_config('request.jwt.claims', json_build_object('sub', v_j, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('inondation', lat0 - 0.06, lng0 + 0.06, null, 'Pompiers sur place, route fermée');
  if v_r->>'resultat' is distinct from 'fusionne' then raise exception 'E31 échec : %', v_r; end if;
  v_r := ia_enregistrer_resume(v_secret, v_ia, 'Résumé écrit avant le 3e témoignage.', 2, v_version);
  if not (v_r->>'nouveaux')::boolean then raise exception 'E31 échec : nouveau témoignage non signalé %', v_r; end if;
  v_r := ia_temoignages(v_secret, v_ia);
  if (v_r->>'nb')::int <> 3 then raise exception 'E31 échec : %', v_r; end if;
  v_version := (v_r->>'version')::timestamptz;
  v_r := ia_enregistrer_resume(v_secret, v_ia, 'Route fermée au radier de la Coulée, environ 40 cm d''eau, pompiers sur place.',
                               3, v_version);
  if not (v_r->>'enregistre')::boolean or (select resume_ia_nb from reports where id = v_ia) <> 3 then
    raise exception 'E31 échec : 3e témoignage non résumé %', v_r;
  end if;

  -- E32 : « rien d'utile » (résumé vide ou trop court) garde l'ancien résumé
  v_r := ia_enregistrer_resume(v_secret, v_ia, '  rien ', 3, v_version + interval '1 second');
  if (v_r->>'enregistre')::boolean or (select resume_ia from reports where id = v_ia) not like 'Route fermée%' then
    raise exception 'E32 échec : %', v_r;
  end if;
  if (select resume_ia_version from reports where id = v_ia) <> v_version + interval '1 second' then
    raise exception 'E32 échec : version non avancée (l''IA serait rappelée pour rien)';
  end if;
  if (select resume_ia_demande_at from reports where id = v_ia) is not null then
    raise exception 'E32 échec : demande toujours marquée en cours';
  end if;

  -- E33 : modération (résumé visible, masqué avec le texte), essai de l'IA
  -- avec un code, limite par heure, interrupteur, purge des témoignages
  perform vigie_ajouter_moderateur('Essai IA', code_ia);
  if not (moderation_liste(code_ia, 'recents') @> jsonb_build_array(jsonb_build_object('id', v_ia, 'resume_ia_nb', 3))) then
    raise exception 'E33 échec : résumé absent de la modération';
  end if;
  perform moderation_action(code_ia, v_ia, 'masquer');
  if (select resume_ia from reports where id = v_ia) is not null
     or exists (select 1 from signalements_proches_v3(lat0, lng0, 20000) s where s.id = v_ia and s.resume_ia is not null) then
    raise exception 'E33 échec : résumé encore visible après masquage';
  end if;
  perform moderation_action(code_ia, v_ia, 'retablir');  -- redemande un résumé (rien ne part : pas d'adresse)
  begin
    perform moderation_ia_essai('mauvais-code-de-test-0000');
    raise exception 'E33 échec : essai de l''IA sans code';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E33 échec : %', sqlerrm; end if;
  end;
  delete from vigie_config where cle = 'ia_resume';
  insert into vigie_config (cle, valeur) values ('ia_max_heure', '1000')
  on conflict (cle) do update set valeur = excluded.valeur;
  select count(*) into v_n from vigie_ia_appels where origine = 'essai';
  perform moderation_ia_essai(code_ia);
  if (select count(*) from vigie_ia_appels where origine = 'essai') <> v_n + 1 then
    raise exception 'E33 échec : essai non compté';
  end if;
  update vigie_config set valeur = '1' where cle = 'ia_max_heure';
  begin
    perform moderation_ia_essai(code_ia);
    raise exception 'E33 échec : limite par heure non appliquée';
  exception when others then
    if sqlerrm not like '%ia_quota%' then raise exception 'E33 échec : %', sqlerrm; end if;
  end;
  insert into vigie_config (cle, valeur) values ('ia_resume', 'non');
  begin
    perform moderation_ia_essai(code_ia);
    raise exception 'E33 échec : IA coupée mais essai accepté';
  exception when others then
    if sqlerrm not like '%ia_coupee%' then raise exception 'E33 échec : %', sqlerrm; end if;
  end;
  delete from vigie_config where cle in ('ia_resume', 'ia_max_heure');
  if not has_function_privilege('anon', 'ia_temoignages(text, uuid)', 'execute')
     or not has_function_privilege('anon', 'moderation_ia_essai(text)', 'execute') then
    raise exception 'E33 échec : le serveur ou la modération ne peut pas appeler l''IA';
  end if;
  update report_temoignages set created_at = now() - interval '8 days'
   where report_id = v_ia and texte like 'Pompiers%';
  perform vigie_purger_donnees_appareil();
  if exists (select 1 from report_temoignages where report_id = v_ia and texte like 'Pompiers%') then
    raise exception 'E33 échec : témoignage de plus de 7 jours non effacé';
  end if;
  delete from moderateurs where nom = 'Essai IA';

  -- E34 : point route — session obligatoire, seulement de vrais
  -- signalements en cours (contenu public), 1 par minute, limite par heure
  perform set_config('request.jwt.claims', '', true);
  begin
    perform ia_point_route_preparer(array[v_ia]);
    raise exception 'E34 échec : point route sans session';
  exception when others then
    if sqlerrm not like '%connexion_requise%' then raise exception 'E34 échec : %', sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_k, 'role', 'authenticated')::text, true);
  begin
    perform ia_point_route_preparer(array_fill(v_ia, array[11]));
    raise exception 'E34 échec : 11 événements acceptés';
  exception when others then
    if sqlerrm not like '%point_route_invalide%' then raise exception 'E34 échec : %', sqlerrm; end if;
  end;
  -- v_ia : inondation en cours ; v_id : terminée (E10) ; un identifiant inconnu
  v_r := ia_point_route_preparer(array[v_ia, v_id, gen_random_uuid()]);
  if jsonb_array_length(v_r) <> 1 or v_r->0->>'id' <> v_ia::text or v_r->0->>'type' <> 'inondation' then
    raise exception 'E34 échec : %', v_r;
  end if;
  if v_r::text like '%' || vigie_device_key('auth:' || v_h::text) || '%' then
    raise exception 'E34 échec : empreinte d''un auteur transmise';
  end if;
  begin
    perform ia_point_route_preparer(array[v_ia]);
    raise exception 'E34 échec : 2e point route dans la minute';
  exception when others then
    if sqlerrm not like '%point_route_trop_tot%' then raise exception 'E34 échec : %', sqlerrm; end if;
  end;
  insert into vigie_config (cle, valeur) values ('ia_point_route_max_heure', '1')
  on conflict (cle) do update set valeur = excluded.valeur;
  perform set_config('request.jwt.claims', json_build_object('sub', v_l, 'role', 'authenticated')::text, true);
  begin
    perform ia_point_route_preparer(array[v_ia]);
    raise exception 'E34 échec : limite par heure non appliquée';
  exception when others then
    if sqlerrm not like '%ia_quota%' then raise exception 'E34 échec : %', sqlerrm; end if;
  end;
  delete from vigie_config where cle = 'ia_point_route_max_heure';
  insert into vigie_config (cle, valeur) values ('ia_resume', 'non');
  begin
    perform ia_point_route_preparer(array[v_ia]);
    raise exception 'E34 échec : IA coupée mais point route accepté';
  exception when others then
    if sqlerrm not like '%ia_coupee%' then raise exception 'E34 échec : %', sqlerrm; end if;
  end;
  delete from vigie_config where cle = 'ia_resume';
  if has_function_privilege('anon', sig_point_route, 'execute')
     or not has_function_privilege('authenticated', sig_point_route, 'execute') then
    raise exception 'E34 échec : droits du point route';
  end if;
  -- la trace avec l'empreinte de session part après 24 heures
  update vigie_ia_appels set created_at = now() - interval '25 hours'
   where origine = 'point_route' and device_key = vigie_device_key('auth:' || v_k::text);
  perform vigie_purger_donnees_appareil();
  if exists (select 1 from vigie_ia_appels where device_key = vigie_device_key('auth:' || v_k::text)) then
    raise exception 'E34 échec : trace du point route gardée plus de 24 heures';
  end if;

  -- E35 : erreurs des téléphones — envoi sans session, nettoyage (ni
  -- coordonnées, ni numéro, ni e-mail, ni fin de lien), regroupement,
  -- plafond par jour, lecture réservée aux modérateurs, purge.
  perform set_config('request.jwt.claims', '', true);
  delete from vigie_erreurs;
  perform vigie_erreur_signaler(
    'TypeError: x est vide à -22.27123, 166.58123 tel 82688100 moi@exemple.nc https://vigie-nc.com/?signalement=abc',
    '/signaler (ecran)', 'Chrome 140 · Android');
  perform vigie_erreur_signaler(
    'TypeError: x est vide à -22.27123, 166.58123 tel 82688100 moi@exemple.nc https://vigie-nc.com/?signalement=abc',
    '/signaler (ecran)', 'Chrome 140 · Android');
  select count(*), max(nombre) into v_n, v_id_n from vigie_erreurs;
  if v_n <> 1 or v_id_n <> 2 then
    raise exception 'E35 échec : regroupement (% lignes, nombre %)', v_n, v_id_n;
  end if;
  if exists (select 1 from vigie_erreurs
             where message ~ '22\.27|166\.58|82688100|moi@|signalement=') then
    raise exception 'E35 échec : texte non nettoyé : %', (select message from vigie_erreurs limit 1);
  end if;
  perform vigie_erreur_signaler('   ', '/', null);
  if (select count(*) from vigie_erreurs) <> 1 then
    raise exception 'E35 échec : message vide enregistré';
  end if;
  -- Erreurs du navigateur (pas de l'appli) : ignorées
  perform vigie_erreur_signaler('ReferenceError: Can''t find variable: __firefox__', '/ (page)', 'Safari 26 · iPhone');
  perform vigie_erreur_signaler('TypeError: undefined is not an object (evaluating ''window.ethereum.selectedAddress = undefined'')', '/', null);
  perform vigie_erreur_signaler('TypeError: x @ <courriel> | @user-script:130:186:45', '/', null);
  if (select count(*) from vigie_erreurs) <> 1 then
    raise exception 'E35 échec : erreur du navigateur enregistrée';
  end if;
  for v_n in 1..305 loop
    perform vigie_erreur_signaler('Erreur numéro ' || v_n::text || ' différente', '/', null);
  end loop;
  if (select count(*) from vigie_erreurs) <> 300 then
    raise exception 'E35 échec : plafond de 300 erreurs par jour (%)', (select count(*) from vigie_erreurs);
  end if;
  perform vigie_ajouter_moderateur('Essai erreurs', code_erreurs);
  v_r := moderation_erreurs(code_erreurs);
  if jsonb_typeof(v_r) <> 'array' or jsonb_array_length(v_r) <> 50 then
    raise exception 'E35 échec : lecture des erreurs (%)', jsonb_array_length(v_r);
  end if;
  begin
    perform moderation_erreurs('mauvais-code-erreurs-000000');
    raise exception 'E35 échec : lecture sans bon code';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E35 échec : %', sqlerrm; end if;
  end;
  if has_table_privilege('anon', 'vigie_erreurs', 'select')
     or has_table_privilege('authenticated', 'vigie_erreurs', 'select')
     or not has_function_privilege('anon', 'vigie_erreur_signaler(text, text, text)', 'execute')
     or has_function_privilege('anon', 'vigie_texte_erreur(text, int)', 'execute') then
    raise exception 'E35 échec : droits des erreurs';
  end if;
  update vigie_erreurs set jour = vigie_jour_local() - 15;
  perform vigie_purger_donnees_appareil();
  if exists (select 1 from vigie_erreurs) then
    raise exception 'E35 échec : erreurs gardées plus de 14 jours';
  end if;

  -- E36 : trajet favori — réglage : abonnement aux alertes obligatoire,
  -- contrôles (ligne, Calédonie, longueur, jours, heures), lecture, droits
  perform set_config('request.jwt.claims', '', true);
  begin
    perform trajet_enregistrer('https://fcm.googleapis.com/fcm/send/essai-trajet-inconnu', ligne_trajet, 31, '06:30', null);
    raise exception 'E36 échec : trajet sans abonnement accepté';
  exception when others then
    if sqlerrm not like '%alertes_inactives%' then raise exception 'E36 échec : %', sqlerrm; end if;
  end;
  -- zones d'alerte à Koumac : loin du trajet, seules les règles du trajet jouent
  insert into push_abonnements (endpoint, p256dh, auth, lat, lng, rayon_km) values
    (ep_trajet, 'cle', 'auth', -20.56, 164.28, 3),
    (ep_trajet2, 'cle', 'auth', -20.56, 164.28, 3),
    (ep_trajet3, 'cle', 'auth', -20.56, 164.28, 3),
    (ep_trajet4, 'cle', 'auth', -20.56, 164.28, 3),
    -- zone d'alerte à La Foa (fin d'alerte de zone, E40)
    (ep_zone, 'cle', 'auth', -21.71, 165.83, 3);
  for v_cas in
    select * from (values
      ('"pas une liste"'::jsonb, 31, '06:30'::text, null::text, 'trajet_invalide'::text),
      ('[[-21.60, 165.45]]', 31, '06:30', null, 'trajet_invalide'),
      ('[[-21.60, "x"], [-21.54, 165.51]]', 31, '06:30', null, 'trajet_invalide'),
      ('[1, 2]', 31, '06:30', null, 'trajet_invalide'),
      ('[[48.85, 2.35], [48.86, 2.36]]', 31, '06:30', null, 'trajet_hors_nc'),
      ('[[-21.60, 165.45], [-21.6001, 165.4501]]', 31, '06:30', null, 'trajet_longueur'),
      (ligne_trajet, 0, '06:30', null, 'trajet_jours'),
      (ligne_trajet, 128, '06:30', null, 'trajet_jours'),
      (ligne_trajet, 31, '25:00', null, 'trajet_heure'),
      (ligne_trajet, 31, '6h30', null, 'trajet_heure'),
      (ligne_trajet, 31, null, null, 'trajet_heure')
    ) as c(points, jours, aller, retour, attendu)
  loop
    begin
      perform trajet_enregistrer(ep_trajet, v_cas.points, v_cas.jours, v_cas.aller, v_cas.retour);
      raise exception 'E36 échec : trajet % accepté', v_cas.points;
    exception when others then
      if sqlerrm not like '%' || v_cas.attendu || '%' then
        raise exception 'E36 échec (%) : %', v_cas.attendu, sqlerrm;
      end if;
    end;
  end loop;
  v_r := trajet_enregistrer(ep_trajet, ligne_trajet, 127, v_dans_5_h, '16:30');
  if not coalesce((v_r->>'ok')::boolean, false) or (v_r->>'longueur_m')::int not between 8000 and 10000 then
    raise exception 'E36 échec : %', v_r;
  end if;
  v_r := trajet_mon(ep_trajet);
  if (v_r->>'jours')::int <> 127 or v_r->>'aller' <> v_dans_5_h or v_r->>'retour' <> '16:30' then
    raise exception 'E36 échec : lecture %', v_r;
  end if;
  if trajet_mon('https://fcm.googleapis.com/fcm/send/essai-trajet-inconnu') is not null then
    raise exception 'E36 échec : trajet lu pour un téléphone sans trajet';
  end if;
  if has_table_privilege('anon', 'push_trajets', 'select')
     or has_table_privilege('authenticated', 'push_trajets', 'select')
     or not has_function_privilege('anon', 'trajet_signalements(jsonb)', 'execute')
     or not has_function_privilege('anon', 'trajet_enregistrer(text, jsonb, int, text, text, boolean)', 'execute')
     or not has_function_privilege('anon', 'trajet_memoire_inondations(jsonb)', 'execute')
     or has_function_privilege('anon', 'trajet_itineraire_autoriser()', 'execute')
     or not has_function_privilege('authenticated', 'trajet_itineraire_autoriser()', 'execute')
     or has_function_privilege('anon', 'vigie_trajets_appeler()', 'execute')
     or has_function_privilege('anon', 'vigie_trajets_dus(timestamptz)', 'execute') then
    raise exception 'E36 échec : droits du trajet';
  end if;

  -- E37 : point sur le trajet — le danger sur la ligne est trouvé (avec sa
  -- place depuis le début), les travaux à 2 km ne le sont pas
  perform set_config('request.jwt.claims', json_build_object('sub', v_m, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('route_coupee', -21.5700, 165.4800, null, null, null, 'Essai trajet');
  v_danger := (v_r->>'id')::uuid;
  perform set_config('request.jwt.claims', json_build_object('sub', v_o, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('travaux', -21.5573, 165.4673, null, null, null, 'Essai trajet loin');
  v_travaux := (v_r->>'id')::uuid;
  perform set_config('request.jwt.claims', '', true);
  select count(*) filter (where s.id = v_danger and s.position_m between 4000 and 5200),
         count(*) filter (where s.id = v_travaux)
    into v_n, v_id_n
  from trajet_signalements(ligne_trajet) s;
  if v_n <> 1 or v_id_n <> 0 then
    raise exception 'E37 échec : danger trouvé % fois, travaux à 2 km % fois', v_n, v_id_n;
  end if;
  begin
    perform * from trajet_signalements('[]');
    raise exception 'E37 échec : trajet vide accepté';
  exception when others then
    if sqlerrm not like '%trajet_invalide%' then raise exception 'E37 échec : %', sqlerrm; end if;
  end;

  -- E38 : alerte pendant l'heure du trajet, même loin de la zone d'alerte ;
  -- rien hors de l'heure du trajet ; jamais deux fois
  v_r := trajet_enregistrer(ep_trajet, ligne_trajet, 127, v_dans_10_min, null);
  perform trajet_enregistrer(ep_trajet2, ligne_trajet, 127, v_dans_5_h, null);
  perform set_config('request.jwt.claims', json_build_object('sub', v_o, 'role', 'authenticated')::text, true);
  v_r := voter_signalement_v3(v_danger, 'present', -21.5650, 165.4800);
  if v_r->>'resultat' is distinct from 'confirme' then raise exception 'E38 échec : vote %', v_r; end if;
  v_r := notif_destinataires(v_secret, v_danger);
  if not ((v_r->'abonnements') @> jsonb_build_array(jsonb_build_object('endpoint', ep_trajet, 'sur_trajet', true, 'sens', 'aller'))) then
    raise exception 'E38 échec : alerte du trajet absente : %', v_r;
  end if;
  if (select (a->>'depuis_depart_m')::int from jsonb_array_elements(v_r->'abonnements') a
       where a->>'endpoint' = ep_trajet) not between 4000 and 5200 then
    raise exception 'E38 échec : place sur le trajet %', v_r;
  end if;
  if (v_r->'abonnements') @> jsonb_build_array(jsonb_build_object('endpoint', ep_trajet2)) then
    raise exception 'E38 échec : alerte envoyée hors de l''heure du trajet';
  end if;
  if (notif_destinataires(v_secret, v_danger)->'abonnements') @> jsonb_build_array(jsonb_build_object('endpoint', ep_trajet)) then
    raise exception 'E38 échec : alerte du trajet envoyée deux fois';
  end if;
  if not exists (select 1 from push_envois e join push_abonnements a on a.id = e.abonnement_id
                 where e.report_id = v_danger and a.endpoint = ep_trajet and e.trajet_at is not null) then
    raise exception 'E38 échec : envoi au titre du trajet non noté';
  end if;

  -- E39 : point « avant départ » — envoyé 30 min avant s'il y a un danger
  -- confirmé, une seule fois ; rien si le trajet est calme (mais noté fait)
  perform trajet_enregistrer(ep_trajet3, '[[-21.10, 164.86], [-21.05, 164.90]]', 127, v_dans_10_min, null);
  if not exists (select 1 from vigie_trajets_dus(now()) d join push_abonnements a on a.id = d.abonnement_id
                 where a.endpoint = ep_trajet) then
    raise exception 'E39 échec : départ dans 10 min non repéré';
  end if;
  begin
    perform trajet_avant_depart('mauvais-secret');
    raise exception 'E39 échec : points avant départ remis sans secret';
  exception when others then
    if sqlerrm not like '%secret_invalide%' then raise exception 'E39 échec : %', sqlerrm; end if;
  end;
  v_r := trajet_avant_depart(v_secret)->'trajets';
  if jsonb_array_length(v_r) <> 1 or v_r->0->>'endpoint' <> ep_trajet or v_r->0->>'sens' <> 'aller'
     or (v_r->0->>'nb')::int <> 1 or v_r->0->'problemes'->0->>'id' <> v_danger::text
     or v_r->0->'problemes'->0->>'type' <> 'route_coupee' then
    raise exception 'E39 échec : %', v_r;
  end if;
  if exists (select 1 from push_trajets t join push_abonnements a on a.id = t.abonnement_id
             where a.endpoint in (ep_trajet, ep_trajet3) and t.verifie_aller is null) then
    raise exception 'E39 échec : départ non noté comme fait';
  end if;
  if jsonb_array_length(trajet_avant_depart(v_secret)->'trajets') <> 0 then
    raise exception 'E39 échec : point avant départ envoyé deux fois';
  end if;
  -- « tout est calme » demandé : le point part aussi sans danger, avec le
  -- nombre de choses à surveiller (ici les travaux de E37, sur cette ligne)
  perform trajet_enregistrer(ep_trajet4, '[[-21.57, 165.45], [-21.545, 165.485]]', 127, v_dans_10_min, null, true);
  if not (trajet_mon(ep_trajet4)->>'calme')::boolean then
    raise exception 'E39 échec : option « tout est calme » non enregistrée';
  end if;
  v_r := trajet_avant_depart(v_secret)->'trajets';
  if jsonb_array_length(v_r) <> 1 or v_r->0->>'endpoint' <> ep_trajet4 or (v_r->0->>'nb')::int <> 0
     or (v_r->0->>'surveiller')::int < 1 or jsonb_array_length(v_r->0->'problemes') <> 0 then
    raise exception 'E39 échec : tout est calme %', v_r;
  end if;
  -- sans adresse d'envoi (essai), l'appel programmé ne fait rien et ne plante pas
  perform vigie_trajets_appeler();

  -- E40 : fin d'alerte — le danger déclaré terminé prévient le téléphone
  -- qui l'a reçu sur son trajet, une seule fois ; rien tant qu'il est en cours
  begin
    perform notif_fin_destinataires('mauvais-secret', v_danger);
    raise exception 'E40 échec : fin remise sans secret';
  exception when others then
    if sqlerrm not like '%secret_invalide%' then raise exception 'E40 échec : %', sqlerrm; end if;
  end;
  if jsonb_array_length(notif_fin_destinataires(v_secret, v_danger)->'abonnements') <> 0 then
    raise exception 'E40 échec : fin annoncée pour un danger en cours';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_m, 'role', 'authenticated')::text, true);
  v_r := voter_signalement_v3(v_danger, 'termine', -21.5700, 165.4800);
  if v_r->>'resultat' is distinct from 'resolu' then raise exception 'E40 échec : clôture %', v_r; end if;
  v_r := notif_fin_destinataires(v_secret, v_danger);
  if not ((v_r->'abonnements') @> jsonb_build_array(jsonb_build_object('endpoint', ep_trajet)))
     or v_r->'report'->>'type' <> 'route_coupee' then
    raise exception 'E40 échec : %', v_r;
  end if;
  if jsonb_array_length(notif_fin_destinataires(v_secret, v_danger)->'abonnements') <> 0 then
    raise exception 'E40 échec : fin envoyée deux fois';
  end if;
  if exists (select 1 from trajet_signalements(ligne_trajet) s where s.id = v_danger) then
    raise exception 'E40 échec : danger terminé encore sur le trajet';
  end if;
  -- fin d'alerte aussi pour une zone d'alerte (La Foa), pas seulement un trajet
  perform set_config('request.jwt.claims', json_build_object('sub', v_q, 'role', 'authenticated')::text, true);
  v_r := creer_signalement_v3('accident', -21.712, 165.832, null, null, null, 'Essai zone');
  v_accident := (v_r->>'id')::uuid;
  perform set_config('request.jwt.claims', json_build_object('sub', v_s, 'role', 'authenticated')::text, true);
  perform voter_signalement_v3(v_accident, 'present', -21.715, 165.832);
  v_r := notif_destinataires(v_secret, v_accident);
  if not ((v_r->'abonnements') @> jsonb_build_array(jsonb_build_object('endpoint', ep_zone, 'sur_trajet', false))) then
    raise exception 'E40 échec : alerte de zone absente %', v_r;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_q, 'role', 'authenticated')::text, true);
  v_r := voter_signalement_v3(v_accident, 'termine', -21.712, 165.832);
  if v_r->>'resultat' is distinct from 'resolu' then raise exception 'E40 échec : clôture zone %', v_r; end if;
  v_r := notif_fin_destinataires(v_secret, v_accident);
  if not ((v_r->'abonnements') @> jsonb_build_array(jsonb_build_object('endpoint', ep_zone, 'sur_trajet', false))) then
    raise exception 'E40 échec : fin d''alerte de zone absente %', v_r;
  end if;
  if jsonb_array_length(notif_fin_destinataires(v_secret, v_accident)->'abonnements') <> 0 then
    raise exception 'E40 échec : fin d''alerte de zone envoyée deux fois';
  end if;

  -- E41 : calcul d'itinéraire — session obligatoire, 20 par jour, trace
  -- effacée après 24 h ; chiffres ; trajet effacé avec l'abonnement
  perform set_config('request.jwt.claims', '', true);
  begin
    perform trajet_itineraire_autoriser();
    raise exception 'E41 échec : itinéraire sans session';
  exception when others then
    if sqlerrm not like '%connexion_requise%' then raise exception 'E41 échec : %', sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_p, 'role', 'authenticated')::text, true);
  for v_n in 1..20 loop
    perform trajet_itineraire_autoriser();
  end loop;
  begin
    perform trajet_itineraire_autoriser();
    raise exception 'E41 échec : 21e itinéraire du jour accepté';
  exception when others then
    if sqlerrm not like '%itineraire_trop%' then raise exception 'E41 échec : %', sqlerrm; end if;
  end;
  update vigie_itineraire_appels set created_at = now() - interval '25 hours'
   where device_key = vigie_device_key('auth:' || v_p::text);
  perform vigie_purger_donnees_appareil();
  if exists (select 1 from vigie_itineraire_appels where device_key = vigie_device_key('auth:' || v_p::text)) then
    raise exception 'E41 échec : trace des itinéraires gardée plus de 24 heures';
  end if;
  perform vigie_ajouter_moderateur('Essai trajet', code_trajet);
  v_n := (moderation_statistiques(code_trajet)->>'abonnes_trajet')::int;
  if v_n is null or v_n < 3 then
    raise exception 'E41 échec : chiffres (% trajets)', v_n;
  end if;
  delete from moderateurs where nom = 'Essai trajet';
  perform trajet_supprimer(ep_trajet2);
  if trajet_mon(ep_trajet2) is not null then raise exception 'E41 échec : trajet non effacé'; end if;
  delete from push_abonnements where endpoint in (ep_trajet, ep_trajet2, ep_trajet3, ep_trajet4, ep_zone);
  if exists (select 1 from push_trajets t where not exists (select 1 from push_abonnements a where a.id = t.abonnement_id)) then
    raise exception 'E41 échec : trajet gardé sans abonnement';
  end if;

  -- E42 : mémoire des inondations du trajet — même endroit inondé 3 jours
  -- différents (dont aujourd'hui, en cours), « il pleut près de la route »
  perform set_config('request.jwt.claims', json_build_object('sub', v_t2, 'role', 'authenticated')::text, true);
  v_inond := (creer_signalement_v3('inondation', -21.585, 165.465, null, null, null, 'Radier essai')->>'id')::uuid;
  update reports set created_at = now() - interval '40 days', expires_at = now() - interval '39 days' where id = v_inond;
  perform set_config('request.jwt.claims', json_build_object('sub', v_t3, 'role', 'authenticated')::text, true);
  v_inond := (creer_signalement_v3('inondation', -21.5852, 165.4652, null, null, null, 'Radier essai')->>'id')::uuid;
  update reports set created_at = now() - interval '10 days', expires_at = now() - interval '9 days' where id = v_inond;
  perform set_config('request.jwt.claims', json_build_object('sub', v_t4, 'role', 'authenticated')::text, true);
  perform creer_signalement_v3('inondation', -21.5849, 165.4651, null, null, null, 'Radier essai');
  perform set_config('request.jwt.claims', '', true);
  v_r := trajet_memoire_inondations(ligne_trajet);
  if jsonb_array_length(v_r->'zones') <> 1 or (v_r->'zones'->0->>'fois')::int <> 3
     or not (v_r->'zones'->0->>'en_cours')::boolean
     or (v_r->'zones'->0->>'position_m')::int not between 1500 and 3000
     or v_r->'zones'->0->>'lieu' <> 'Radier essai'
     or not (v_r->>'pluie_en_cours')::boolean then
    raise exception 'E42 échec : %', v_r;
  end if;
  v_r := trajet_memoire_inondations('[[-21.10, 164.86], [-21.05, 164.90]]');
  if jsonb_array_length(v_r->'zones') <> 0 or (v_r->>'pluie_en_cours')::boolean then
    raise exception 'E42 échec : inondation trouvée sur un trajet sans inondation %', v_r;
  end if;

  -- E43 : historique de la modération — tout ce qui a été publié, du plus
  -- récent au plus ancien ; effacer un essai (carte prévenue, journal),
  -- code obligatoire
  perform set_config('request.jwt.claims', json_build_object('sub', v_u, 'role', 'authenticated')::text, true);
  v_id := (creer_signalement_v3('route_coupee', -20.70, 164.95, null, null, null, 'Essai historique')->>'id')::uuid;
  update reports set created_at = now() - interval '60 days', expires_at = now() - interval '59 days' where id = v_id;
  perform set_config('request.jwt.claims', json_build_object('sub', v_u2, 'role', 'authenticated')::text, true);
  v_id2 := (creer_signalement_v3('inondation', -20.71, 164.96, null, null, null, 'Essai historique 2')->>'id')::uuid;
  perform set_config('request.jwt.claims', '', true);
  begin
    perform moderation_liste('mauvais-code-historique-000', 'historique');
    raise exception 'E43 échec : historique lu sans code';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E43 échec : %', sqlerrm; end if;
  end;
  perform vigie_ajouter_moderateur('Essai historique', code_historique);
  v_r := moderation_liste(code_historique, 'historique');
  select o into v_n from jsonb_array_elements(v_r) with ordinality x(e, o) where e->>'id' = v_id2::text;
  select o into v_id_n from jsonb_array_elements(v_r) with ordinality x(e, o) where e->>'id' = v_id::text;
  if v_n is null or v_id_n is null or v_n > v_id_n then
    raise exception 'E43 échec : historique (récent %, ancien %)', v_n, v_id_n;
  end if;
  if moderation_liste(code_historique, 'recents') @> jsonb_build_array(jsonb_build_object('id', v_id)) then
    raise exception 'E43 échec : signalement de 60 jours dans les récents';
  end if;
  begin
    perform moderation_action('mauvais-code-historique-000', v_id2, 'effacer');
    raise exception 'E43 échec : effacé sans code';
  exception when others then
    if sqlerrm not like '%code_invalide%' then raise exception 'E43 échec : %', sqlerrm; end if;
  end;
  select count(*) into v_n from vigie_signal;
  perform moderation_action(code_historique, v_id2, 'effacer');
  if exists (select 1 from reports where id = v_id2)
     or exists (select 1 from report_authors where report_id = v_id2) then
    raise exception 'E43 échec : essai non effacé';
  end if;
  if (select count(*) from vigie_signal) <> v_n + 1 then
    raise exception 'E43 échec : la carte n''est pas prévenue';
  end if;
  if not exists (select 1 from moderation_journal
                 where report_id = v_id2 and action = 'effacer'
                   and detail like 'inondation · Essai historique 2 · %') then
    raise exception 'E43 échec : journal (%)', (select detail from moderation_journal where report_id = v_id2);
  end if;
  -- Déjà terminé : effacé sans prévenir la carte
  select count(*) into v_n from vigie_signal;
  perform moderation_action(code_historique, v_id, 'effacer');
  if exists (select 1 from reports where id = v_id) or (select count(*) from vigie_signal) <> v_n then
    raise exception 'E43 échec : effacement d''un signalement terminé';
  end if;
  begin
    perform moderation_action(code_historique, v_id, 'effacer');
    raise exception 'E43 échec : effacé deux fois';
  exception when others then
    if sqlerrm not like '%signalement_introuvable%' then raise exception 'E43 échec : %', sqlerrm; end if;
  end;
  delete from moderateurs where nom = 'Essai historique';

  -- E44 : appareils de l'équipe — dès l'ouverture de la modération, plus
  -- comptés, et ce qui l'avait été est retiré (une seule fois)
  perform set_config('request.jwt.claims', json_build_object('sub', v_eq, 'role', 'authenticated')::text, true);
  v_cle := vigie_device_key('auth:' || v_eq::text);
  perform vigie_presence('essai-equipe');
  if not exists (select 1 from vigie_activite where cle = v_cle) then
    raise exception 'E44 échec : appareil non compté avant';
  end if;
  select nouveaux into v_n from vigie_stats_jour where jour = vigie_jour_local();
  perform vigie_ajouter_moderateur('Essai equipe', code_equipe);
  perform moderation_verifier(code_equipe);
  if exists (select 1 from vigie_activite where cle = v_cle)
     or exists (select 1 from vigie_visiteurs where cle = v_cle) then
    raise exception 'E44 échec : comptage de l''équipe gardé';
  end if;
  if (select nouveaux from vigie_stats_jour where jour = vigie_jour_local()) <> v_n - 1 then
    raise exception 'E44 échec : nouveau visiteur non retiré';
  end if;
  perform vigie_presence('essai-equipe');
  if exists (select 1 from vigie_activite where cle = v_cle) then
    raise exception 'E44 échec : appareil de l''équipe compté';
  end if;
  select nouveaux into v_n from vigie_stats_jour where jour = vigie_jour_local();
  perform moderation_verifier(code_equipe);
  if (select nouveaux from vigie_stats_jour where jour = vigie_jour_local()) <> v_n then
    raise exception 'E44 échec : retiré deux fois';
  end if;
  if coalesce((moderation_statistiques(code_equipe)->>'appareils_equipe')::int, 0) < 1 then
    raise exception 'E44 échec : chiffres sans les appareils de l''équipe';
  end if;
  perform set_config('request.jwt.claims', '', true);
  perform moderation_verifier(code_equipe);  -- sans session : rien à noter
  if has_table_privilege('anon', 'public.vigie_appareils_equipe', 'select')
     or has_table_privilege('authenticated', 'public.vigie_appareils_equipe', 'select')
     or has_function_privilege('anon', 'vigie_noter_appareil_equipe()', 'execute')
     or has_function_privilege('authenticated', 'vigie_noter_appareil_equipe()', 'execute') then
    raise exception 'E44 échec : droits des appareils de l''équipe';
  end if;
  update vigie_appareils_equipe set derniere_vue = now() - interval '13 months' where cle = v_cle;
  perform vigie_purger_donnees_appareil();
  if exists (select 1 from vigie_appareils_equipe where cle = v_cle) then
    raise exception 'E44 échec : appareil gardé plus d''un an sans passage';
  end if;
  delete from moderateurs where nom = 'Essai equipe';

  -- E45 : périmètre d'une commune — l'agent ne voit et ne modère que son
  -- périmètre, ses annonces ne vont qu'aux zones qui le touchent, et ce qui
  -- est réservé à l'équipe lui est refusé.
  perform set_config('request.jwt.claims', '', true);
  begin
    perform vigie_ajouter_perimetre('essai-commune', 'Commune d''essai', 48.85, 2.35, 5);
    raise exception 'E45 échec : périmètre hors de la Calédonie accepté';
  exception when others then
    if sqlerrm not like '%position_hors_nc%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  perform vigie_ajouter_perimetre('essai-commune', 'Commune d''essai', lat0, lng0, 5);
  begin
    perform vigie_ajouter_agent('Essai agent', code_agent, 'commune-inconnue');
    raise exception 'E45 échec : agent créé avec un périmètre inconnu';
  exception when others then
    if sqlerrm not like '%perimetre_introuvable%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  perform vigie_ajouter_agent('Essai agent', code_agent, 'essai-commune');
  perform vigie_ajouter_moderateur('Essai national', code_national);
  if not exists (select 1 from moderation_journal
                 where action = 'moderateurs_ajout' and detail = 'Essai agent (Commune d''essai)') then
    raise exception 'E45 échec : ajout de l''agent sans sa commune dans le journal';
  end if;
  v_r := moderation_verifier(code_agent);
  if v_r->'perimetre'->>'id' is distinct from 'essai-commune'
     or (v_r->'perimetre'->>'rayon_m')::int <> 5000 then
    raise exception 'E45 échec : périmètre de l''agent %', v_r;
  end if;
  if moderation_verifier(code_national)->'perimetre' <> 'null'::jsonb then
    raise exception 'E45 échec : l''équipe a un périmètre';
  end if;

  -- Un danger dans le périmètre (à 1 km), des travaux dehors (≈ 20 km)
  insert into reports (type, lat, lng, lieu) values ('danger', lat0 + 0.009, lng0, 'Essai dedans')
  returning id into v_dedans;
  insert into reports (type, lat, lng, lieu) values ('travaux', lat0 + 0.18, lng0, 'Essai dehors')
  returning id into v_dehors;
  v_r := moderation_liste(code_agent, 'recents');
  if not (v_r @> jsonb_build_array(jsonb_build_object('id', v_dedans)))
     or v_r @> jsonb_build_array(jsonb_build_object('id', v_dehors)) then
    raise exception 'E45 échec : liste de l''agent hors périmètre';
  end if;
  v_r := moderation_liste(code_national, 'recents');
  if not (v_r @> jsonb_build_array(jsonb_build_object('id', v_dedans)))
     or not (v_r @> jsonb_build_array(jsonb_build_object('id', v_dehors))) then
    raise exception 'E45 échec : l''équipe ne voit pas tout';
  end if;
  begin
    perform moderation_action(code_agent, v_dehors, 'retirer');
    raise exception 'E45 échec : l''agent retire un signalement hors périmètre';
  exception when others then
    if sqlerrm not like '%hors_perimetre%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_chantier(code_agent, v_dehors, 'Mairie', vigie_jour_local() + 10);
    raise exception 'E45 échec : l''agent fixe un chantier hors périmètre';
  exception when others then
    if sqlerrm not like '%hors_perimetre%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_action(code_agent, v_dedans, 'effacer');
    raise exception 'E45 échec : l''agent efface un signalement';
  exception when others then
    if sqlerrm not like '%reserve_equipe%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  perform moderation_action(code_agent, v_dedans, 'verifier', 'Commune d''essai');
  if (select source_officielle from reports where id = v_dedans) is distinct from 'Commune d''essai' then
    raise exception 'E45 échec : vérification de l''agent dans son périmètre';
  end if;
  begin
    perform moderation_statistiques(code_agent);
    raise exception 'E45 échec : chiffres ouverts à l''agent';
  exception when others then
    if sqlerrm not like '%reserve_equipe%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_erreurs(code_agent);
    raise exception 'E45 échec : erreurs ouvertes à l''agent';
  exception when others then
    if sqlerrm not like '%reserve_equipe%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_ia_essai(code_agent);
    raise exception 'E45 échec : essai de l''IA ouvert à l''agent';
  exception when others then
    if sqlerrm not like '%reserve_equipe%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  begin
    perform moderation_alertes_etat(code_agent, 'https://fcm.googleapis.com/fcm/send/essai-agent');
    raise exception 'E45 échec : alarme de sécurité ouverte à l''agent';
  exception when others then
    if sqlerrm not like '%reserve_equipe%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;

  -- Annonce de la commune : seulement les zones d'alerte qui touchent le
  -- périmètre (5 km) ; garde-fous comptés à part de toute la Calédonie.
  select (moderation_annonces(code_agent)->>'abonnes')::int into v_id_n;
  insert into push_abonnements (endpoint, p256dh, auth, lat, lng, rayon_km) values
    ('https://fcm.googleapis.com/fcm/send/essai-commune-dedans', 'cle', 'auth', lat0, lng0 + 0.01, 3),
    ('https://fcm.googleapis.com/fcm/send/essai-commune-7km', 'cle', 'auth', lat0 - 0.063, lng0, 3),
    ('https://fcm.googleapis.com/fcm/send/essai-commune-9km', 'cle', 'auth', lat0 - 0.081, lng0, 3),
    ('https://fcm.googleapis.com/fcm/send/essai-commune-loin', 'cle', 'auth', -20.70, 164.90, 10);
  select (moderation_annonces(code_national)->>'publiees_24h')::int into v_n;
  v_r := moderation_annonce_publier(code_agent, 'vigilance', 'Essai commune : radier fermé.', 'Commune d''essai', 6, true);
  v_ann_c := (v_r->>'id')::uuid;
  if v_r->'zone'->>'id' is distinct from 'essai-commune'
     or (select perimetre_id from annonces where id = v_ann_c) is distinct from 'essai-commune' then
    raise exception 'E45 échec : annonce de l''agent sans sa commune %', v_r;
  end if;
  if (moderation_annonces(code_national)->>'publiees_24h')::int <> v_n then
    raise exception 'E45 échec : annonce de la commune comptée pour toute la Calédonie';
  end if;
  if not (annonces_actives() @> jsonb_build_array(jsonb_build_object(
            'id', v_ann_c, 'zone', jsonb_build_object('id', 'essai-commune', 'rayon_m', 5000)))) then
    raise exception 'E45 échec : annonce de la commune absente ou sans zone : %', annonces_actives();
  end if;
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_secret is null then
    v_secret := 'secret-essai-commune-0000000000000000';
    insert into vigie_config (cle, valeur) values ('notif_secret', v_secret);
  end if;
  v_r := annonce_destinataires(v_secret, v_ann_c);
  if not ((v_r->'abonnements') @> '[{"endpoint": "https://fcm.googleapis.com/fcm/send/essai-commune-dedans"}]'::jsonb)
     or not ((v_r->'abonnements') @> '[{"endpoint": "https://fcm.googleapis.com/fcm/send/essai-commune-7km"}]'::jsonb)
     or (v_r->'abonnements') @> '[{"endpoint": "https://fcm.googleapis.com/fcm/send/essai-commune-9km"}]'::jsonb
     or (v_r->'abonnements') @> '[{"endpoint": "https://fcm.googleapis.com/fcm/send/essai-commune-loin"}]'::jsonb
     or v_r->'annonce'->'zone'->>'id' is distinct from 'essai-commune' then
    raise exception 'E45 échec : destinataires de l''annonce de la commune %', v_r;
  end if;
  v_r := moderation_annonces(code_agent);
  if v_r->'perimetre'->>'id' is distinct from 'essai-commune'
     or (v_r->>'abonnes')::int <> v_id_n + 2
     or not ((v_r->'annonces') @> jsonb_build_array(jsonb_build_object('id', v_ann_c))) then
    raise exception 'E45 échec : annonces vues par l''agent %', v_r;
  end if;
  v_r := moderation_annonce_publier(code_national, 'info', 'Essai national pendant l''essai commune.');
  v_ann_n := (v_r->>'id')::uuid;
  if (moderation_annonces(code_agent)->'annonces') @> jsonb_build_array(jsonb_build_object('id', v_ann_n)) then
    raise exception 'E45 échec : l''agent voit les annonces de toute la Calédonie dans sa liste';
  end if;
  begin
    perform moderation_annonce_retirer(code_agent, v_ann_n);
    raise exception 'E45 échec : l''agent retire une annonce de toute la Calédonie';
  exception when others then
    if sqlerrm not like '%annonce_introuvable%' then raise exception 'E45 échec : %', sqlerrm; end if;
  end;
  perform moderation_annonce_retirer(code_agent, v_ann_c);
  if annonces_actives() @> jsonb_build_array(jsonb_build_object('id', v_ann_c)) then
    raise exception 'E45 échec : annonce retirée par l''agent encore visible';
  end if;

  -- Changer les droits déclenche l'alarme ; un périmètre utilisé ne
  -- s'efface pas ; rien n'est lisible depuis l'appli.
  perform vigie_ajouter_perimetre('essai-commune', 'Commune d''essai', lat0, lng0, 8);
  if not exists (select 1 from moderation_journal
                 where action = 'moderateurs_perimetre' and detail like 'Commune d''essai : 8.0 km%') then
    raise exception 'E45 échec : rayon changé sans alarme';
  end if;
  begin
    delete from perimetres where id = 'essai-commune';
    raise exception 'E45 échec : périmètre utilisé effacé';
  exception when foreign_key_violation then
    null;
  end;
  perform vigie_limiter_moderateur('Essai agent', null);
  if not exists (select 1 from moderation_journal
                 where action = 'moderateurs_perimetre' and detail = 'Essai agent → toute la Calédonie') then
    raise exception 'E45 échec : agent remis sur toute la Calédonie sans alarme';
  end if;
  if not ((moderation_liste(code_agent, 'recents')) @> jsonb_build_array(jsonb_build_object('id', v_dehors))) then
    raise exception 'E45 échec : agent remis sur toute la Calédonie mais limité';
  end if;
  if has_table_privilege('anon', 'public.perimetres', 'select')
     or has_table_privilege('authenticated', 'public.perimetres', 'select')
     or has_function_privilege('anon', 'vigie_ajouter_agent(text, text, text)', 'execute')
     or has_function_privilege('authenticated', 'vigie_limiter_moderateur(text, text)', 'execute')
     or has_function_privilege('anon', 'vigie_ajouter_perimetre(text, text, double precision, double precision, numeric)', 'execute')
     or has_function_privilege('anon', 'vigie_dans_perimetre(text, double precision, double precision)', 'execute') then
    raise exception 'E45 échec : périmètres accessibles depuis l''appli';
  end if;
  delete from annonces where texte like 'Essai%';
  delete from push_abonnements where endpoint like '%essai-commune%';
  delete from reports where id in (v_dedans, v_dehors);
  delete from moderateurs where nom in ('Essai agent', 'Essai national');
  delete from perimetres where id = 'essai-commune';

  -- E46 · Revue de sécurité du 11/11/2026 : droits de l'appli réduits à la
  -- lecture, inscription aux alertes avec de vraies clés et plafonnée par heure.
  declare
    ep text := 'https://fcm.googleapis.com/fcm/send/essai-securite-';
    p256 text := repeat('B', 87);
    cle_auth text := repeat('a', 22);
    v_deja int;
    v_max int;
  begin
    if has_table_privilege('anon', 'public.vigie_signal', 'truncate')
       or has_table_privilege('authenticated', 'public.vigie_signal', 'trigger')
       or has_table_privilege('anon', 'public.vigie_annonce_signal', 'truncate')
       or has_table_privilege('anon', 'public.zones', 'references')
       or not has_table_privilege('anon', 'public.vigie_signal', 'select') then
      raise exception 'E46 échec : droits des tables publiques';
    end if;
    if has_function_privilege('anon', 'vigie_abonnements_max_heure()', 'execute') then
      raise exception 'E46 échec : plafond des inscriptions lisible depuis l''appli';
    end if;
    if not exists (select 1 from pg_proc where proname = 'vigie_texte_erreur'
                   and array_to_string(proconfig, ',') like 'search_path=%') then
      raise exception 'E46 échec : vigie_texte_erreur sans search_path';
    end if;
    -- Clés fantaisistes : refusées.
    begin
      perform notif_abonner(ep || 'faux', 'cle', 'auth', -22.27, 166.45, 5);
      raise exception 'E46 échec : abonnement avec de fausses clés accepté';
    exception when others then
      if sqlerrm not like '%abonnement_invalide%' then raise exception 'E46 échec : %', sqlerrm; end if;
    end;
    -- Plafond : quelques nouvelles inscriptions de plus que celles de l'heure
    -- (rien de réel n'est effacé : l'essai à blanc passe aussi sur la base).
    v_deja := (select count(*) from push_abonnements where created_at > now() - interval '1 hour');
    v_max := greatest(v_deja + 2, 5);
    insert into vigie_config (cle, valeur) values ('abonnements_max_heure', v_max::text)
      on conflict (cle) do update set valeur = excluded.valeur;
    for i in 1..(v_max - v_deja) loop
      perform notif_abonner(ep || i, p256, cle_auth, -22.27, 166.45, 5);
    end loop;
    begin
      perform notif_abonner(ep || 'de-trop', p256, cle_auth, -22.27, 166.45, 5);
      raise exception 'E46 échec : plafond des inscriptions dépassé';
    exception when others then
      if sqlerrm not like '%abonnements_trop%' then raise exception 'E46 échec : %', sqlerrm; end if;
    end;
    -- Changer de lieu ou de rayon : jamais bloqué par le plafond.
    perform notif_abonner(ep || '1', p256, cle_auth, -22.20, 166.40, 10);
    if (select rayon_km from push_abonnements where endpoint = ep || '1') <> 10 then
      raise exception 'E46 échec : changement de rayon refusé';
    end if;
    -- 1 km : lieu gardé à ~100 m (3 décimales) ; 3 km et plus : ~1 km ;
    -- une autre distance est refusée.
    perform notif_abonner(ep || '1', p256, cle_auth, -22.27654, 166.45678, 1);
    if (select lat::text || ',' || lng::text || ',' || rayon_km from push_abonnements where endpoint = ep || '1')
       <> '-22.277,166.457,1' then
      raise exception 'E46 échec : lieu à 1 km mal arrondi';
    end if;
    perform notif_abonner(ep || '1', p256, cle_auth, -22.27654, 166.45678, 3);
    if (select lat::text || ',' || lng::text from push_abonnements where endpoint = ep || '1') <> '-22.28,166.46' then
      raise exception 'E46 échec : lieu à 3 km mal arrondi';
    end if;
    begin
      perform notif_abonner(ep || '1', p256, cle_auth, -22.27, 166.45, 2);
      raise exception 'E46 échec : distance de 2 km acceptée';
    exception when others then
      if sqlerrm not like '%rayon_invalide%' then raise exception 'E46 échec : %', sqlerrm; end if;
    end;
    delete from push_abonnements where endpoint like ep || '%';
    delete from vigie_config where cle = 'abonnements_max_heure';
  end;

  -- E47 : photo d'abord — analyse de photo par l'IA : session obligatoire,
  -- 10 par heure par session, limite pour toute la base, interrupteurs,
  -- droits, trace effacée après 24 heures
  perform set_config('request.jwt.claims', '', true);
  begin
    perform ia_photo_autoriser();
    raise exception 'E47 échec : analyse de photo sans session';
  exception when others then
    if sqlerrm not like '%connexion_requise%' then raise exception 'E47 échec : %', sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_ph, 'role', 'authenticated')::text, true);
  for i in 1..10 loop
    perform ia_photo_autoriser();
  end loop;
  if (select count(*) from vigie_ia_appels
      where origine = 'photo' and device_key = vigie_device_key('auth:' || v_ph::text)) <> 10 then
    raise exception 'E47 échec : appels non notés';
  end if;
  begin
    perform ia_photo_autoriser();
    raise exception 'E47 échec : 11e analyse dans l''heure acceptée';
  exception when others then
    if sqlerrm not like '%photo_ia_heure%' then raise exception 'E47 échec : %', sqlerrm; end if;
  end;
  -- limite pour toute la base (une autre session)
  perform set_config('request.jwt.claims', json_build_object('sub', v_ph2, 'role', 'authenticated')::text, true);
  insert into vigie_config (cle, valeur) values ('ia_photo_max_heure', '1')
  on conflict (cle) do update set valeur = excluded.valeur;
  begin
    perform ia_photo_autoriser();
    raise exception 'E47 échec : limite par heure de la base non appliquée';
  exception when others then
    if sqlerrm not like '%ia_quota%' then raise exception 'E47 échec : %', sqlerrm; end if;
  end;
  delete from vigie_config where cle = 'ia_photo_max_heure';
  -- interrupteur propre à la photo, puis interrupteur commun
  insert into vigie_config (cle, valeur) values ('ia_photo', 'non')
  on conflict (cle) do update set valeur = excluded.valeur;
  begin
    perform ia_photo_autoriser();
    raise exception 'E47 échec : analyse coupée mais acceptée';
  exception when others then
    if sqlerrm not like '%ia_coupee%' then raise exception 'E47 échec : %', sqlerrm; end if;
  end;
  delete from vigie_config where cle = 'ia_photo';
  insert into vigie_config (cle, valeur) values ('ia_resume', 'non')
  on conflict (cle) do update set valeur = excluded.valeur;
  begin
    perform ia_photo_autoriser();
    raise exception 'E47 échec : IA coupée mais analyse acceptée';
  exception when others then
    if sqlerrm not like '%ia_coupee%' then raise exception 'E47 échec : %', sqlerrm; end if;
  end;
  delete from vigie_config where cle = 'ia_resume';
  perform ia_photo_autoriser();
  if has_function_privilege('anon', sig_photo, 'execute')
     or not has_function_privilege('authenticated', sig_photo, 'execute')
     or has_function_privilege('authenticated', 'vigie_ia_photo_max_heure()', 'execute') then
    raise exception 'E47 échec : droits de l''analyse de photo';
  end if;
  update vigie_ia_appels set created_at = now() - interval '25 hours'
   where origine = 'photo' and device_key in (vigie_device_key('auth:' || v_ph::text), vigie_device_key('auth:' || v_ph2::text));
  perform vigie_purger_donnees_appareil();
  if exists (select 1 from vigie_ia_appels
             where device_key in (vigie_device_key('auth:' || v_ph::text), vigie_device_key('auth:' || v_ph2::text))) then
    raise exception 'E47 échec : trace de l''analyse gardée plus de 24 heures';
  end if;
  perform set_config('request.jwt.claims', '', true);

  -- E48 : Vigie NC Pro — une commune publie elle-même un point officiel
  -- (« Vérifié · <commune> ») : seulement dans son périmètre, source choisie
  -- par la base, pas de doublon avec un signalement d'habitant, durée ou date
  -- de fin, sans alerte si demandé, les votes ne le retirent pas, la commune
  -- le prolonge ou le retire, 50 par jour, droits.
  declare
    code_pro constant text := 'code-essai-pro-commune-000000';
    code_pro_eq constant text := 'code-essai-pro-equipe-0000000';
    -- Koné ; 0,0018° de latitude ≈ 200 m, 0,2° ≈ 22 km
    plat constant double precision := -21.0600;
    plng constant double precision := 164.8600;
    v_cit uuid := gen_random_uuid();
    v_cit2 uuid := gen_random_uuid();
    v_coupee uuid;
    v_chantier_pro uuid;
    v_inond_cit uuid;
    v_equipe_pro uuid;
  begin
    perform vigie_ajouter_perimetre('essai-pro', 'Commune pro d''essai', plat, plng, 10);
    perform vigie_ajouter_agent('Essai pro agent', code_pro, 'essai-pro');
    perform vigie_ajouter_moderateur('Essai pro equipe', code_pro_eq);

    begin
      perform moderation_publier_officiel('mauvais-code-0000000000', 'route_coupee', plat, plng, 'Essai');
      raise exception 'E48 échec : publication sans bon code';
    exception when others then
      if sqlerrm not like '%code_invalide%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    begin
      perform moderation_publier_officiel(code_pro, 'route_coupee', plat + 0.2, plng, 'Essai dehors');
      raise exception 'E48 échec : publication hors du périmètre acceptée';
    exception when others then
      if sqlerrm not like '%hors_perimetre%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    begin
      perform moderation_publier_officiel(code_pro, 'route_coupee', plat, plng, '  ');
      raise exception 'E48 échec : publication sans lieu acceptée';
    exception when others then
      if sqlerrm not like '%lieu_manquant%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    begin
      perform moderation_publier_officiel(code_pro, 'route_coupee', plat, plng, 'Essai', null, 200);
      raise exception 'E48 échec : durée de 200 h acceptée';
    exception when others then
      if sqlerrm not like '%duree_invalide%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    begin
      perform moderation_publier_officiel(code_pro, 'route_coupee', plat, plng, 'Essai', null, 24, vigie_jour_local() + 5);
      raise exception 'E48 échec : date de fin pour une route coupée acceptée';
    exception when others then
      if sqlerrm not like '%chantier_type_invalide%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    begin
      perform moderation_publier_officiel(code_pro, 'sos', plat, plng, 'Essai');
      raise exception 'E48 échec : SOS publié';
    exception when others then
      if sqlerrm not like '%type_invalide%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;

    -- Route coupée sans alerte : « Vérifié · Commune pro d'essai », 24 h
    v_r := moderation_publier_officiel(code_pro, 'route_coupee', plat, plng, 'Radier d''essai',
                                       'Radier fermé (essai).', 24, null, false, 'Source inventée');
    v_coupee := (v_r->>'id')::uuid;
    if v_r->>'resultat' is distinct from 'cree' or v_r->>'source' is distinct from 'Commune pro d''essai' then
      raise exception 'E48 échec : publication %', v_r;
    end if;
    if (select source_officielle from reports where id = v_coupee) is distinct from 'Commune pro d''essai'
       or (select expires_at from reports where id = v_coupee) <> now() + interval '24 hours'
       or (select notifie_at from reports where id = v_coupee) is null
       or exists (select 1 from report_authors where report_id = v_coupee) then
      raise exception 'E48 échec : point officiel mal enregistré';
    end if;
    if not exists (select 1 from moderation_journal
                   where moderateur = 'Essai pro agent' and action = 'publier' and report_id = v_coupee
                     and detail like '%sans alerte%') then
      raise exception 'E48 échec : publication absente du journal';
    end if;

    -- Une habitante a déjà signalé l'inondation : pas de doublon, elle devient « Vérifié »
    perform set_config('request.jwt.claims', json_build_object('sub', v_cit, 'role', 'authenticated')::text, true);
    v_r := creer_signalement_v3('inondation', plat + 0.02, plng, null, 'Eau sur la route (essai pro)', null, 'Essai pro');
    v_inond_cit := (v_r->>'id')::uuid;
    perform set_config('request.jwt.claims', '', true);
    v_r := moderation_publier_officiel(code_pro, 'inondation', plat + 0.0218, plng, 'Radier d''essai 2');
    if v_r->>'resultat' is distinct from 'verifie_existant' or (v_r->>'id')::uuid <> v_inond_cit then
      raise exception 'E48 échec : doublon au lieu de vérifier le signalement %', v_r;
    end if;
    if (select source_officielle from reports where id = v_inond_cit) is distinct from 'Commune pro d''essai'
       or (select description from reports where id = v_inond_cit) is distinct from 'Eau sur la route (essai pro)'
       or (select expires_at from reports where id = v_inond_cit) < now() + interval '24 hours' then
      raise exception 'E48 échec : signalement de l''habitante mal vérifié';
    end if;

    -- Travaux avec date de fin : sur la carte jusqu'au soir de ce jour (Nouméa)
    v_r := moderation_publier_officiel(code_pro, 'travaux', plat - 0.03, plng, 'Chantier d''essai',
                                       null, null, vigie_jour_local() + 30);
    v_chantier_pro := (v_r->>'id')::uuid;
    if (select fin_annoncee from reports where id = v_chantier_pro) <> vigie_jour_local() + 30
       or (select expires_at from reports where id = v_chantier_pro)
          <> ((vigie_jour_local() + 31)::timestamp at time zone 'Pacific/Noumea') then
      raise exception 'E48 échec : chantier publié %', v_r;
    end if;

    -- L'équipe écrit sa source ; sans source : refusé
    begin
      perform moderation_publier_officiel(code_pro_eq, 'danger', lat0, lng0, 'Essai équipe');
      raise exception 'E48 échec : équipe sans source acceptée';
    exception when others then
      if sqlerrm not like '%source_manquante%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    v_r := moderation_publier_officiel(code_pro_eq, 'danger', lat0 - 0.2, lng0, 'Essai équipe',
                                       null, 6, null, false, 'Réseau routier (essai)');
    v_equipe_pro := (v_r->>'id')::uuid;
    if v_r->>'source' is distinct from 'Réseau routier (essai)' then
      raise exception 'E48 échec : source de l''équipe %', v_r;
    end if;

    -- Listes : la commune voit les siens, pas ceux d'ailleurs
    v_r := moderation_publications(code_pro);
    if not (v_r @> jsonb_build_array(jsonb_build_object('id', v_coupee, 'publie', true, 'actif', true)))
       or not (v_r @> jsonb_build_array(jsonb_build_object('id', v_inond_cit, 'publie', true)))
       or not (v_r @> jsonb_build_array(jsonb_build_object('id', v_chantier_pro)))
       or v_r @> jsonb_build_array(jsonb_build_object('id', v_equipe_pro)) then
      raise exception 'E48 échec : publications de la commune %', v_r;
    end if;
    if not (moderation_publications(code_pro_eq) @> jsonb_build_array(jsonb_build_object('id', v_equipe_pro))) then
      raise exception 'E48 échec : l''équipe ne voit pas ses publications';
    end if;

    -- Les votes ne retirent pas un point officiel
    perform set_config('request.jwt.claims', json_build_object('sub', v_cit2, 'role', 'authenticated')::text, true);
    v_r := voter_signalement_v3(v_coupee, 'termine', plat, plng);
    if v_r->>'resultat' is distinct from 'verifie' or (v_r->>'resolu')::boolean then
      raise exception 'E48 échec : point officiel retiré par un vote %', v_r;
    end if;
    perform set_config('request.jwt.claims', '', true);

    -- Prolonger : la commune, dans son périmètre, pas les chantiers
    perform moderation_prolonger(code_pro, v_coupee, 48);
    if (select expires_at from reports where id = v_coupee) <> now() + interval '48 hours' then
      raise exception 'E48 échec : prolongation';
    end if;
    begin
      perform moderation_prolonger(code_pro, v_chantier_pro, 48);
      raise exception 'E48 échec : chantier prolongé à l''heure';
    exception when others then
      if sqlerrm not like '%chantier_type_invalide%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    begin
      perform moderation_prolonger(code_pro, v_equipe_pro, 48);
      raise exception 'E48 échec : prolongation hors du périmètre';
    exception when others then
      if sqlerrm not like '%hors_perimetre%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;
    begin
      perform moderation_prolonger(code_pro, v_coupee, 0);
      raise exception 'E48 échec : prolongation de 0 h';
    exception when others then
      if sqlerrm not like '%duree_invalide%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;

    -- Retirer (action déjà connue de la modération)
    perform moderation_action(code_pro, v_coupee, 'retirer');
    if (select resolved_at from reports where id = v_coupee) is null then
      raise exception 'E48 échec : point officiel non retiré';
    end if;

    -- 50 publications par jour et par modérateur
    insert into moderation_journal (moderateur, action, detail)
    select 'Essai pro agent', 'publier', 'remplissage' from generate_series(1, vigie_pro_publications_max_jour());
    begin
      perform moderation_publier_officiel(code_pro, 'danger', plat, plng + 0.01, 'Essai de trop');
      raise exception 'E48 échec : 51e publication du jour acceptée';
    exception when others then
      if sqlerrm not like '%trop_de_publications%' then raise exception 'E48 échec : %', sqlerrm; end if;
    end;

    if not has_function_privilege('authenticated', 'moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text)', 'execute')
       or has_function_privilege('anon', 'moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text)', 'execute')
       or not has_function_privilege('authenticated', 'moderation_publications(text)', 'execute')
       or has_function_privilege('anon', 'moderation_publications(text)', 'execute')
       or not has_function_privilege('authenticated', 'moderation_prolonger(text, uuid, int)', 'execute')
       or has_function_privilege('anon', 'moderation_prolonger(text, uuid, int)', 'execute')
       or has_function_privilege('anon', 'vigie_pro_publications_max_jour()', 'execute') then
      raise exception 'E48 échec : droits de l''Espace Pro';
    end if;

    delete from reports where id in (v_coupee, v_inond_cit, v_chantier_pro, v_equipe_pro);
    delete from moderation_journal where moderateur in ('Essai pro agent', 'Essai pro equipe');
    delete from moderateurs where nom in ('Essai pro agent', 'Essai pro equipe');
    delete from perimetres where id = 'essai-pro';
  end;

  raise notice 'ESSAIS OK (48)';
end
$essais$;
