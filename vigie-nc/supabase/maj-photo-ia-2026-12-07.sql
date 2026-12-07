-- =====================================================================
-- Vigie NC — MISE À JOUR « PHOTO D'ABORD » (07/12/2026), en une seule partie
-- À lancer dans une requête neuve de l'éditeur SQL Supabase (ré-exécutable
-- sans risque). Même contenu que schema.sql, qui reste le script de référence.
--   - l'écran Signaler commence par la photo ; l'IA propose le type
--     d'événement et floute les personnes et les plaques ;
--   - ici : les limites de cette analyse (10 par heure et 30 par jour par
--     téléphone, 200 par heure pour toute la base) et son interrupteur.
-- Résultat attendu : « Success. No rows returned ».
-- =====================================================================

alter table vigie_ia_appels drop constraint if exists vigie_ia_appels_origine_check;
alter table vigie_ia_appels add constraint vigie_ia_appels_origine_check
  check (origine in ('resume', 'essai', 'point_route', 'photo'));

-- ---------------------------------------------------------------------
-- Photo d'abord (/signaler, décision de Patrice du 07/12/2026) : l'IA
-- regarde la photo, propose le type d'événement et une courte description,
-- et dit où flouter les personnes et les plaques.
--   - le téléphone envoie à /api/analyser-photo la photo déjà préparée chez
--     lui (réduite, visages floutés, sans métadonnées) avec sa session
--     anonyme ; ni position ni lieu. Rien n'est gardé, ni photo ni réponse ;
--   - ia_photo_autoriser vérifie la session et les limites, et note l'appel :
--     10 analyses par heure et 30 par jour par session ;
--     vigie_ia_photo_max_heure() pour toute la base (200 par heure par
--     défaut, clé 'ia_photo_max_heure') ;
--   - couper l'analyse seule (éditeur SQL) :
--       insert into vigie_config (cle, valeur) values ('ia_photo', 'non')
--       on conflict (cle) do update set valeur = excluded.valeur;
--     la rallumer : delete from vigie_config where cle = 'ia_photo';
--     L'interrupteur commun 'ia_resume' la coupe aussi ;
--   - la trace (empreinte de session + heure) est effacée après 24 heures.
-- ---------------------------------------------------------------------
create or replace function vigie_ia_photo_max_heure()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select least(greatest(coalesce(
    (select case when valeur ~ '^[0-9]{1,5}$' then valeur::int end
     from vigie_config where cle = 'ia_photo_max_heure'),
    200), 1), 10000);
$$;

create or replace function ia_photo_autoriser()
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_key text := vigie_cle_session();
begin
  if v_key is null then
    raise exception 'connexion_requise';
  end if;
  if not vigie_ia_active()
     or coalesce((select valeur from vigie_config where cle = 'ia_photo'), 'oui') = 'non' then
    raise exception 'ia_coupee';
  end if;
  if (
    select count(*) from vigie_ia_appels
    where origine = 'photo' and device_key = v_key and created_at > now() - interval '1 hour'
  ) >= 10 then
    raise exception 'photo_ia_heure';
  end if;
  if (
    select count(*) from vigie_ia_appels
    where origine = 'photo' and device_key = v_key and created_at > now() - interval '24 hours'
  ) >= 30 then
    raise exception 'photo_ia_jour';
  end if;
  if (
    select count(*) from vigie_ia_appels
    where origine = 'photo' and created_at > now() - interval '1 hour'
  ) >= vigie_ia_photo_max_heure() then
    raise exception 'ia_quota';
  end if;

  insert into vigie_ia_appels (report_id, origine, device_key) values (null, 'photo', v_key);
end;
$$;

revoke execute on function vigie_ia_photo_max_heure() from public, anon, authenticated;
revoke execute on function ia_photo_autoriser() from public, anon;
grant execute on function ia_photo_autoriser() to authenticated;
