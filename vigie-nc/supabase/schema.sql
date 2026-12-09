-- =====================================================================
-- Vigie NC — schéma Supabase / PostGIS (Sprint 2 — maquettes)
--
-- À exécuter dans l'éditeur SQL Supabase (SQL Editor > New query > Run).
-- Le script est ré-exécutable : il fonctionne sur une base vide comme sur
-- une base où une version précédente a déjà été passée (il migre alors
-- les données existantes). Il peut être lancé d'un bloc depuis l'éditeur
-- SQL : les nouvelles valeurs de type ne sont utilisées qu'en texte dans
-- les fonctions, ce qui évite l'erreur « unsafe use of new value ».
--
-- Principes :
--   - toutes les écritures passent par des fonctions (RPC) contrôlées côté
--     serveur : le téléphone ne peut plus choisir lui-même l'expiration ou
--     le nombre de confirmations d'un signalement ;
--   - chaque téléphone écrit avec une session ANONYME Supabase (auth.uid(),
--     signé par Supabase) : jamais avec un identifiant qu'il aurait choisi
--     lui-même, qu'un script pourrait changer à chaque requête ;
--   - cet identifiant n'est jamais lisible publiquement (sinon on pourrait
--     reconstituer les déplacements d'une personne à partir de ses
--     signalements) et il est stocké sous forme d'empreinte, jamais en
--     clair ;
--   - un même événement signalé plusieurs fois à proximité = un seul point
--     sur la carte, avec un compteur de confirmations.
-- =====================================================================

create extension if not exists postgis with schema extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------
-- Types de signalement
-- (« incivilité » et « véhicule volé » volontairement absents : on s'en
-- tient à des informations d'infrastructure vérifiables)
-- ---------------------------------------------------------------------
do $$
begin
  create type report_type as enum (
    'sos',
    'trafic_dense',
    'accident',
    'route_coupee',
    'inondation',
    'chaussee_degradee',
    'autre',
    'danger',
    'travaux',
    'meteo'
  );
exception
  when duplicate_object then null;
end $$;

-- Valeurs ajoutées après le Sprint 1 (sans effet si elles existent déjà)
alter type report_type add value if not exists 'danger';
alter type report_type add value if not exists 'travaux';
alter type report_type add value if not exists 'meteo';
-- Feu de brousse ou fumée sur la route (saison des feux : septembre à décembre)
alter type report_type add value if not exists 'feu';

-- Empreinte de l'identifiant d'appareil (lib/device-id.ts). L'identifiant
-- brut reste sur le téléphone ; la base ne garde que son empreinte.
create or replace function vigie_device_key(p_device_id text)
returns text
language sql
immutable
set search_path = public, extensions
as $$
  select encode(digest('vigie-nc:' || p_device_id, 'sha256'), 'hex');
$$;

-- ---------------------------------------------------------------------
-- Zones suivies (historique — branché au Sprint 3)
-- ---------------------------------------------------------------------
create table if not exists zones (
  id text primary key,
  name text not null,
  risk_label text,
  geom geography(point, 4326) not null,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Signalements
-- ---------------------------------------------------------------------
create table if not exists reports (
  id uuid primary key default gen_random_uuid(),
  type report_type not null,
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  geom geography(point, 4326),
  zone_id text references zones(id),
  photo_url text,
  confirmations int not null default 0,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '4 hours')
);

alter table reports add column if not exists infirmations int not null default 0;
alter table reports add column if not exists last_confirmed_at timestamptz;
-- Rempli quand l'événement est déclaré terminé (par son auteur ou par la
-- majorité des votes). On garde la ligne : elle nourrit l'historique.
alter table reports add column if not exists resolved_at timestamptz;
-- Détails saisis à l'étape 3 du signalement
alter table reports add column if not exists description text;
alter table reports add column if not exists niveau_risque text;
-- Lieu lisible (« RT1, Dumbéa »), déduit de la position sur le téléphone
alter table reports add column if not exists lieu text;
-- Rempli à la main par l'équipe (mairie, pompiers…) : niveau « Vérifié »
alter table reports add column if not exists source_officielle text;
-- Info relayée (vue sur Facebook, à la radio, par SMS…) par quelqu'un qui
-- n'est pas forcément sur place ; nul = signalement fait sur le terrain.
alter table reports add column if not exists relais_source text;
-- Rempli quand la modération a masqué la photo et la description (après
-- signalements de contenu ou à la main). Le contenu retiré est gardé à
-- part dans report_contenu_masque, illisible depuis l'appli.
alter table reports add column if not exists contenu_masque_at timestamptz;
-- Rempli quand l'alerte (notification) de ce signalement est partie :
-- un signalement ne déclenche qu'une seule fois.
alter table reports add column if not exists notifie_at timestamptz;
-- Chantier de longue durée (travaux seulement) : date de fin annoncée par
-- une source officielle (mairie, Province…), fixée par la modération avec
-- moderation_chantier(). Le signalement reste sur la carte jusqu'au soir
-- de ce jour, heure de Nouméa ; les « C'est terminé » ne l'effacent pas.
alter table reports add column if not exists fin_annoncee date;
-- Résumé automatique (IA) des témoignages, dès que 2 personnes au moins
-- ont décrit l'événement (voir « Résumé automatique » plus bas). Public
-- comme la description, jamais de lien avec qui a écrit.
alter table reports add column if not exists resume_ia text;
-- nombre de témoignages résumés
alter table reports add column if not exists resume_ia_nb int;
-- heure du dernier témoignage pris en compte (rien de nouveau = pas d'appel)
alter table reports add column if not exists resume_ia_version timestamptz;
-- demande en cours auprès du serveur (une seule à la fois)
alter table reports add column if not exists resume_ia_demande_at timestamptz;

do $$
begin
  alter table reports add constraint reports_resume_ia_longueur
    check (resume_ia is null or char_length(resume_ia) <= 240);
exception when duplicate_object then null;
end $$;
do $$
begin
  alter table reports add constraint reports_description_longueur
    check (description is null or char_length(description) <= 200);
exception when duplicate_object then null;
end $$;
do $$
begin
  alter table reports add constraint reports_niveau_risque_valeurs
    check (niveau_risque is null or niveau_risque in ('faible', 'moyen', 'eleve'));
exception when duplicate_object then null;
end $$;
do $$
begin
  alter table reports add constraint reports_lieu_longueur
    check (lieu is null or char_length(lieu) <= 80);
exception when duplicate_object then null;
end $$;
do $$
begin
  alter table reports add constraint reports_relais_source_valeurs
    check (relais_source is null or relais_source in ('facebook', 'radio', 'sms', 'autre'));
exception when duplicate_object then null;
end $$;
do $$
begin
  alter table reports add constraint reports_source_longueur
    check (source_officielle is null or char_length(source_officielle) <= 60);
exception when duplicate_object then null;
end $$;

create index if not exists reports_geom_idx on reports using gist (geom);
create index if not exists reports_expires_at_idx on reports (expires_at);
create index if not exists reports_type_expires_idx on reports (type, expires_at);
create index if not exists reports_created_at_idx on reports (created_at desc);

-- Auteur d'un signalement — table privée, jamais lisible depuis l'appli.
create table if not exists report_authors (
  report_id uuid primary key references reports(id) on delete cascade,
  device_key text not null,
  created_at timestamptz not null default now()
);
create index if not exists report_authors_device_idx
  on report_authors (device_key, created_at desc);

-- Votes « toujours là » / « c'est terminé » — un vote par appareil et par
-- signalement (modifiable). Table privée elle aussi.
create table if not exists report_votes (
  report_id uuid not null references reports(id) on delete cascade,
  device_key text not null,
  vote text not null check (vote in ('present', 'termine')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (report_id, device_key)
);
create index if not exists report_votes_device_idx
  on report_votes (device_key, updated_at desc);

-- Signalements de contenu (photo ou texte qui pose problème) — un par
-- appareil et par signalement. Table privée.
create table if not exists report_flags (
  report_id uuid not null references reports(id) on delete cascade,
  device_key text not null,
  motif text not null check (motif in ('donnee_personnelle', 'inapproprie', 'hors_sujet')),
  created_at timestamptz not null default now(),
  primary key (report_id, device_key)
);
create index if not exists report_flags_device_idx
  on report_flags (device_key, created_at desc);

-- Photo et description retirées par la modération, gardées à part pour
-- pouvoir les rétablir en cas d'erreur (effacées après 90 jours par la
-- purge). Table privée.
create table if not exists report_contenu_masque (
  report_id uuid primary key references reports(id) on delete cascade,
  photo_url text,
  description text,
  raison text not null check (raison in ('signalements', 'moderation')),
  masque_at timestamptz not null default now()
);

-- Témoignages : le texte de CHAQUE personne qui décrit l'événement (le
-- sien à la création, puis celui des doublons fusionnés). La description
-- publique reste la première ; ces textes servent seulement au résumé
-- automatique. Table privée : un témoignage par session et par
-- signalement (modifiable), effacé 7 jours après par la purge.
create table if not exists report_temoignages (
  report_id uuid not null references reports(id) on delete cascade,
  device_key text not null,
  texte text not null check (char_length(texte) between 1 and 200),
  created_at timestamptz not null default now(),
  primary key (report_id, device_key)
);
create index if not exists report_temoignages_created_idx
  on report_temoignages (created_at);

-- Signalements en cours créés avant les témoignages : leur description
-- devient le premier témoignage (sans effet ensuite).
insert into report_temoignages (report_id, device_key, texte, created_at)
select r.id, a.device_key, r.description, r.created_at
from reports r
join report_authors a on a.report_id = r.id
where r.description is not null
  and r.contenu_masque_at is null
  and r.resolved_at is null
  and r.expires_at > now()
  and r.created_at > now() - interval '7 days'
on conflict (report_id, device_key) do nothing;

-- ---------------------------------------------------------------------
-- Migration depuis le Sprint 1 (sans effet sur une base neuve)
-- ---------------------------------------------------------------------
drop trigger if exists trg_enforce_report_rate_limit on reports;
drop function if exists enforce_report_rate_limit();

do $$
begin
  -- 1. device_hash en clair dans `reports` -> empreinte dans report_authors
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'reports' and column_name = 'device_hash'
  ) then
    insert into report_authors (report_id, device_key, created_at)
    select id, vigie_device_key(device_hash), created_at
    from reports
    where device_hash is not null
    on conflict (report_id) do nothing;

    drop policy if exists "reports insertion anonyme" on reports;
    alter table reports drop column device_hash;
  end if;

  -- 2. report_confirmations -> report_votes
  if to_regclass('public.report_confirmations') is not null then
    insert into report_votes (report_id, device_key, vote, created_at, updated_at)
    select report_id, vigie_device_key(device_hash), 'present', created_at, created_at
    from report_confirmations
    on conflict (report_id, device_key) do nothing;

    drop table report_confirmations cascade;
  end if;
end $$;

drop function if exists extend_report_on_confirmation();

-- ---------------------------------------------------------------------
-- Colonne géographique maintenue automatiquement depuis lat/lng
-- ---------------------------------------------------------------------
create or replace function sync_report_geom()
returns trigger
language plpgsql
set search_path = public, extensions
as $$
begin
  new.geom := st_setsrid(st_makepoint(new.lng, new.lat), 4326)::geography;
  return new;
end;
$$;

drop trigger if exists trg_sync_report_geom on reports;
create trigger trg_sync_report_geom
before insert or update of lat, lng on reports
for each row execute function sync_report_geom();

-- ---------------------------------------------------------------------
-- Règles métier par type de signalement
-- ---------------------------------------------------------------------

-- Rayon dans lequel un nouveau signalement du même type est considéré
-- comme le même événement (0 = jamais regroupé). Un accident est
-- ponctuel ; une inondation ou une route coupée couvre une portion de
-- route plus longue, signalée par des gens qui ne sont pas au même endroit.
create or replace function vigie_rayon_fusion_m(p_type report_type)
returns int
language sql
immutable
set search_path = public
as $$
  select case p_type::text
    when 'accident'          then 300
    when 'danger'            then 300
    when 'travaux'           then 300
    when 'trafic_dense'      then 500
    when 'route_coupee'      then 800
    when 'inondation'        then 1000
    when 'feu'               then 1500  -- la fumée se voit de plusieurs points de la route
    when 'meteo'             then 2000
    when 'chaussee_degradee' then 150
    else 0  -- 'sos' et 'autre' : jamais regroupés
  end;
$$;

-- Durée de vie sans nouvelle confirmation. Chaque « toujours là » relance
-- ce compte à rebours à partir de maintenant.
create or replace function vigie_duree_vie(p_type report_type)
returns interval
language sql
immutable
set search_path = public
as $$
  select case p_type::text
    when 'trafic_dense'      then interval '1 hour'
    when 'accident'          then interval '2 hours'
    when 'sos'               then interval '2 hours'
    when 'danger'            then interval '3 hours'
    when 'meteo'             then interval '3 hours'
    when 'route_coupee'      then interval '4 hours'
    when 'inondation'        then interval '4 hours'
    when 'feu'               then interval '4 hours'
    when 'travaux'           then interval '3 days'
    when 'chaussee_degradee' then interval '3 days'
    else interval '3 hours'
  end;
$$;

-- Chantier : date de fin au plus 6 mois après aujourd'hui.
-- ⚠️ Doit rester aligné sur CHANTIER_JOURS_MAX dans lib/chantier.ts.
create or replace function vigie_chantier_jours_max()
returns int
language sql
immutable
set search_path = public
as $$ select 183 $$;

-- Ordre des niveaux de risque saisis par les usagers
create or replace function vigie_rang_risque(p_niveau text)
returns int
language sql
immutable
set search_path = public
as $$
  select case p_niveau when 'faible' then 1 when 'moyen' then 2 when 'eleve' then 3 else 0 end;
$$;

-- Paramètres privés (adresse du serveur d'envoi, secret, hôte des photos…)
-- Créée ici car les règles ci-dessous la lisent. Voir « Alertes » plus bas
-- pour les valeurs à renseigner.
create table if not exists vigie_config (
  cle text primary key,
  valeur text not null
);

-- Une photo n'est acceptée que si elle vient du dossier report-photos de
-- NOTRE projet Supabase (clé 'photo_host' de vigie_config, ex.
-- 'abcd.supabase.co'). Sans cette clé, aucune photo n'est acceptée : une
-- adresse vers un autre site permettrait de relever l'adresse IP de chaque
-- personne qui ouvre la fiche.
create or replace function vigie_photo_url_valide(p_url text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_host text;
  v_prefixe text;
begin
  if p_url is null then
    return true;
  end if;
  select valeur into v_host from vigie_config where cle = 'photo_host';
  if v_host is null then
    return false;
  end if;
  v_prefixe := 'https://' || v_host || '/storage/v1/object/public/report-photos/';
  return left(p_url, length(v_prefixe)) = v_prefixe
     and substr(p_url, length(v_prefixe) + 1) ~ '^[A-Za-z0-9._-]{1,100}$';
end;
$$;

-- Emprise de la Nouvelle-Calédonie (Grande Terre, Belep, îles Loyauté,
-- île des Pins) — refuse les positions aberrantes ou envoyées par des robots.
create or replace function vigie_dans_nc(p_lat double precision, p_lng double precision)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p_lat between -23.2 and -19.0 and p_lng between 163.0 and 168.6;
$$;

-- ---------------------------------------------------------------------
-- Identité anonyme vérifiée
--   Chaque téléphone ouvre une session ANONYME Supabase (Authentication >
--   Sign In / Providers > « Allow anonymous sign-ins ») : pas de compte,
--   pas d'e-mail. Supabase limite ces connexions par adresse IP, et
--   Cloudflare Turnstile les protège si la clé est configurée.
--   Les fonctions ci-dessous ne font JAMAIS confiance à un identifiant
--   envoyé par le téléphone : elles utilisent auth.uid(), signé par
--   Supabase. La base ne garde que son empreinte, comme avant.
-- ---------------------------------------------------------------------
create or replace function vigie_cle_session()
returns text
language sql
stable
security definer
set search_path = public, extensions
as $$
  select case when auth.uid() is null then null
              else vigie_device_key('auth:' || auth.uid()::text) end;
$$;

-- On confirme ou déclare terminé seulement ce qu'on voit : à moins de 5 km.
-- ⚠️ Doit rester aligné sur MAX_WITNESS_DISTANCE_M dans lib/types.ts.
create or replace function vigie_distance_temoin_m()
returns int
language sql
immutable
set search_path = public
as $$
  select 5000;
$$;

-- Types qui déclenchent une alerte, et qu'un seul « C'est terminé » ne
-- peut pas retirer de la carte.
-- ⚠️ Doit rester aligné sur ALERT_TYPES dans lib/types.ts.
create or replace function vigie_est_danger(p_type report_type)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p_type::text in ('accident', 'route_coupee', 'inondation', 'feu', 'danger', 'meteo');
$$;

-- Anti-abus : 1 signalement (ou relais) par minute et 20 par jour par session.
create or replace function vigie_limite_signalements(p_key text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_dernier timestamptz;
  v_nb int;
begin
  select max(created_at), count(*) filter (where created_at > now() - interval '24 hours')
  into v_dernier, v_nb
  from report_authors
  where device_key = p_key;
  if v_dernier is not null and now() - v_dernier < interval '60 seconds' then
    raise exception 'rate_limit';
  end if;
  if v_nb >= 20 then
    raise exception 'rate_limit_jour';
  end if;
end;
$$;

-- Photos déposées par cette session dans la dernière heure (règle de
-- dépôt du dossier report-photos, plus bas : 5 par heure au plus).
create or replace function vigie_photos_recentes()
returns int
language sql
stable
security definer
set search_path = public, storage
as $$
  select count(*)::int
  from storage.objects
  where bucket_id = 'report-photos'
    and owner_id = auth.uid()::text
    and created_at > now() - interval '1 hour';
$$;

-- ---------------------------------------------------------------------
-- Vote (fonction interne, non appelable depuis l'appli)
-- ---------------------------------------------------------------------
create or replace function vigie_appliquer_vote(
  p_report_id uuid,
  p_device_key text,
  p_vote text
)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_report reports%rowtype;
  v_auteur text;
  v_precedent text;
begin
  select * into v_report from reports where id = p_report_id for update;
  if not found then
    raise exception 'signalement_introuvable';
  end if;
  if v_report.resolved_at is not null or v_report.expires_at <= now() then
    raise exception 'signalement_termine';
  end if;

  select device_key into v_auteur from report_authors where report_id = p_report_id;

  -- L'auteur peut clore son propre signalement, mais pas le confirmer.
  -- Un signalement vérifié par une source officielle ne se clôt que par la
  -- modération, même par son auteur.
  if v_auteur = p_device_key then
    if p_vote = 'present' then
      raise exception 'propre_signalement';
    end if;
    if v_report.source_officielle is not null then
      return 'verifie';
    end if;
    update reports set resolved_at = now(), expires_at = now() where id = p_report_id;
    return 'resolu';
  end if;

  select vote into v_precedent
  from report_votes
  where report_id = p_report_id and device_key = p_device_key;

  if v_precedent = p_vote then
    return 'deja_vote';
  end if;

  if v_precedent is null then
    insert into report_votes (report_id, device_key, vote)
    values (p_report_id, p_device_key, p_vote);
  else
    update report_votes
    set vote = p_vote, updated_at = now()
    where report_id = p_report_id and device_key = p_device_key;
  end if;

  -- Compteurs recalculés depuis les votes (source de vérité unique).
  update reports r
  set confirmations = c.presents,
      infirmations = c.termines
  from (
    select
      count(*) filter (where vote = 'present')::int as presents,
      count(*) filter (where vote = 'termine')::int as termines
    from report_votes
    where report_id = p_report_id
  ) c
  where r.id = p_report_id
  returning r.* into v_report;

  if p_vote = 'present' then
    update reports
    set expires_at = greatest(expires_at, now() + vigie_duree_vie(type)),
        last_confirmed_at = now()
    where id = p_report_id;
    return 'confirme';
  end if;

  -- p_vote = 'termine'
  -- Vérifié : l'avis est noté (affiché « contesté »), seule la modération
  -- retire le signalement.
  if v_report.source_officielle is not null then
    return 'verifie';
  end if;

  -- Danger (accident, route coupée, inondation, danger, météo) : il ne
  -- disparaît pas sur l'avis d'une seule personne. Il faut au moins 2
  -- « C'est terminé », et plus de « terminé » que de « toujours là ».
  if vigie_est_danger(v_report.type) then
    if v_report.infirmations >= 2 and v_report.infirmations > v_report.confirmations then
      update reports set resolved_at = now(), expires_at = now() where id = p_report_id;
      return 'resolu';
    end if;
    return 'conteste';
  end if;

  -- Autres types (travaux, trafic, chaussée, autre) : clos si les
  -- « terminé » l'emportent, sinon il s'efface dans 30 min au plus, sauf
  -- nouvelle confirmation.
  if v_report.infirmations > v_report.confirmations then
    update reports set resolved_at = now(), expires_at = now() where id = p_report_id;
    return 'resolu';
  end if;

  update reports
  set expires_at = least(expires_at, now() + interval '30 minutes')
  where id = p_report_id;
  return 'en_baisse';
end;
$$;

-- ---------------------------------------------------------------------
-- Anciennes versions supprimées : elles faisaient confiance à un
-- identifiant inventé par le téléphone (p_device_id), qu'un script pouvait
-- changer à chaque requête. Remplacées par les versions _v3 (session
-- anonyme Supabase).
-- ---------------------------------------------------------------------
drop function if exists creer_signalement(report_type, double precision, double precision, text, text);
drop function if exists creer_signalement(report_type, double precision, double precision, text, text, text, text, text);
drop function if exists voter_signalement(uuid, text, text);
drop function if exists signalements_proches(double precision, double precision, integer, text);
drop function if exists signalements_proches_v2(double precision, double precision, integer, text);
drop function if exists signalement_detail(uuid, text);
drop function if exists signalement_detail_v2(uuid, text);
drop function if exists relayer_signalement(report_type, double precision, double precision, text, text, text);
drop function if exists signaler_contenu(uuid, text, text);

-- ---------------------------------------------------------------------
-- RPC : créer un signalement (ou confirmer l'existant s'il s'agit du
-- même événement). Session anonyme obligatoire.
--   select creer_signalement_v3('inondation', -22.27, 166.45);
-- Retour : {"id": "...", "resultat": "cree" | "fusionne" | "deja_signale"}
-- Le SOS n'est pas un signalement : il ne publie rien (écran /sos).
-- ---------------------------------------------------------------------
create or replace function creer_signalement_v3(
  p_type report_type,
  p_lat double precision,
  p_lng double precision,
  p_photo_url text default null,
  p_description text default null,
  p_niveau_risque text default null,
  p_lieu text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_key text := vigie_cle_session();
  v_point geography;
  v_existant record;
  v_rayon int;
  v_id uuid;
  v_description text := nullif(btrim(p_description), '');
  v_niveau text := nullif(btrim(p_niveau_risque), '');
  v_lieu text := left(nullif(btrim(p_lieu), ''), 80);
begin
  if v_key is null then
    raise exception 'connexion_requise';
  end if;
  if p_type is null or p_type::text = 'sos' then
    raise exception 'type_invalide';
  end if;
  if p_lat is null or p_lng is null or not vigie_dans_nc(p_lat, p_lng) then
    raise exception 'position_hors_nc';
  end if;
  if not vigie_photo_url_valide(p_photo_url) then
    raise exception 'photo_invalide';
  end if;
  if v_description is not null and char_length(v_description) > 200 then
    raise exception 'description_trop_longue';
  end if;
  if v_niveau is not null and v_niveau not in ('faible', 'moyen', 'eleve') then
    raise exception 'niveau_invalide';
  end if;

  perform vigie_limite_signalements(v_key);

  v_point := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;
  v_rayon := vigie_rayon_fusion_m(p_type);
  if v_rayon > 0 then
    select r.id, a.device_key as auteur
    into v_existant
    from reports r
    left join report_authors a on a.report_id = r.id
    where r.type = p_type
      and r.resolved_at is null
      and r.expires_at > now()
      and st_dwithin(r.geom, v_point, v_rayon)
    order by st_distance(r.geom, v_point)
    limit 1;

    if found then
      if v_existant.auteur = v_key then
        return jsonb_build_object('id', v_existant.id, 'resultat', 'deja_signale');
      end if;

      perform vigie_appliquer_vote(v_existant.id, v_key, 'present');

      -- Complète l'événement existant avec ce qui lui manquait (sauf si la
      -- modération a masqué son contenu : on ne le remplace pas).
      update reports
      set photo_url = case when contenu_masque_at is null
                           then coalesce(photo_url, p_photo_url) else photo_url end,
          description = case when contenu_masque_at is null
                             then coalesce(description, v_description) else description end,
          lieu = coalesce(lieu, v_lieu),
          niveau_risque = case
            when vigie_rang_risque(v_niveau) > vigie_rang_risque(niveau_risque) then v_niveau
            else niveau_risque
          end
      where id = v_existant.id;

      -- Son texte n'est plus perdu : il rejoint les témoignages (un par
      -- session). À partir de 2, l'IA en fait un résumé.
      if v_description is not null then
        insert into report_temoignages (report_id, device_key, texte)
        values (v_existant.id, v_key, v_description)
        on conflict (report_id, device_key) do update
          set texte = excluded.texte, created_at = now();
        perform vigie_demander_resume(v_existant.id);
      end if;

      return jsonb_build_object('id', v_existant.id, 'resultat', 'fusionne');
    end if;
  end if;

  insert into reports (type, lat, lng, photo_url, description, niveau_risque, lieu, expires_at)
  values (p_type, p_lat, p_lng, p_photo_url, v_description, v_niveau, v_lieu,
          now() + vigie_duree_vie(p_type))
  returning id into v_id;

  insert into report_authors (report_id, device_key) values (v_id, v_key);

  if v_description is not null then
    insert into report_temoignages (report_id, device_key, texte)
    values (v_id, v_key, v_description);
  end if;

  return jsonb_build_object('id', v_id, 'resultat', 'cree');
end;
$$;

-- ---------------------------------------------------------------------
-- RPC : voter sur un signalement. Session anonyme obligatoire ; sauf pour
-- l'auteur, il faut envoyer sa position et être à moins de 5 km.
--   select voter_signalement_v3('<uuid>', 'present', -22.27, 166.45);
-- Retour : {"resultat": "confirme" | "en_baisse" | "conteste" | "verifie"
--          | "resolu" | "deja_vote", ...}
-- ---------------------------------------------------------------------
create or replace function voter_signalement_v3(
  p_report_id uuid,
  p_vote text,
  p_lat double precision default null,
  p_lng double precision default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_key text := vigie_cle_session();
  v_resultat text;
  v_report reports%rowtype;
  v_auteur text;
begin
  if v_key is null then
    raise exception 'connexion_requise';
  end if;
  if p_vote is null or p_vote not in ('present', 'termine') then
    raise exception 'vote_invalide';
  end if;

  -- Garde-fou contre les votes en rafale (30 par tranche de 10 minutes).
  if (
    select count(*) from report_votes
    where device_key = v_key and updated_at > now() - interval '10 minutes'
  ) >= 30 then
    raise exception 'rate_limit';
  end if;

  select * into v_report from reports where id = p_report_id;
  if not found then
    raise exception 'signalement_introuvable';
  end if;
  select device_key into v_auteur from report_authors where report_id = p_report_id;

  -- Seuls les témoins votent (à moins de 5 km) ; l'auteur peut clore son
  -- signalement d'où il veut.
  if v_auteur is distinct from v_key then
    if p_lat is null or p_lng is null then
      raise exception 'position_requise';
    end if;
    if st_distance(v_report.geom, st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography)
       > vigie_distance_temoin_m() then
      raise exception 'trop_loin';
    end if;
  end if;

  v_resultat := vigie_appliquer_vote(p_report_id, v_key, p_vote);

  select * into v_report from reports where id = p_report_id;

  return jsonb_build_object(
    'resultat', v_resultat,
    'confirmations', v_report.confirmations,
    'infirmations', v_report.infirmations,
    'expires_at', v_report.expires_at,
    'resolu', v_report.resolved_at is not null
  );
end;
$$;

-- ---------------------------------------------------------------------
-- RPC : signalements actifs autour d'une position (SOS exclus : le SOS ne
-- publie rien). Sans position (p_lat/p_lng nuls) : tous les signalements
-- actifs. Le rayon est borné entre 500 m et 20 km. Sans session, la
-- lecture marche aussi (est_auteur et mon_vote restent vides).
--   select * from signalements_proches_v3(-22.27, 166.45, 5000);
-- ---------------------------------------------------------------------
-- Colonnes fin_annoncee (chantiers) puis resume_ia / resume_ia_nb (résumé
-- automatique) ajoutées en fin de liste : le type renvoyé change, il faut
-- supprimer l'ancienne version avant (droits redonnés en bas).
drop function if exists signalements_proches_v3(double precision, double precision, integer);
create or replace function signalements_proches_v3(
  p_lat double precision default null,
  p_lng double precision default null,
  p_rayon_m int default 5000
)
returns table (
  id uuid,
  type report_type,
  lat double precision,
  lng double precision,
  photo_url text,
  description text,
  niveau_risque text,
  lieu text,
  source_officielle text,
  relais_source text,
  confirmations int,
  infirmations int,
  created_at timestamptz,
  expires_at timestamptz,
  last_confirmed_at timestamptz,
  distance_m double precision,
  est_auteur boolean,
  mon_vote text,
  actif boolean,
  fin_annoncee date,
  resume_ia text,
  resume_ia_nb int
)
language sql
stable
security definer
set search_path = public, extensions
as $$
  with
    moi as (
      select vigie_cle_session() as cle
    ),
    centre as (
      select case when p_lat is null or p_lng is null then null
                  else st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography end as pt
    )
  select
    r.id, r.type, r.lat, r.lng, r.photo_url, r.description, r.niveau_risque,
    r.lieu, r.source_officielle, r.relais_source, r.confirmations, r.infirmations,
    r.created_at, r.expires_at, r.last_confirmed_at,
    case when c.pt is null then null else st_distance(r.geom, c.pt) end as distance_m,
    coalesce(a.device_key = m.cle, false) as est_auteur,
    v.vote as mon_vote,
    true as actif,
    r.fin_annoncee,
    case when r.contenu_masque_at is null then r.resume_ia end as resume_ia,
    case when r.contenu_masque_at is null and r.resume_ia is not null then r.resume_ia_nb end as resume_ia_nb
  from reports r
  cross join moi m
  cross join centre c
  left join report_authors a on a.report_id = r.id
  left join report_votes v on v.report_id = r.id and v.device_key = m.cle
  where r.expires_at > now()
    and r.resolved_at is null
    and r.type::text <> 'sos'
    and (
      c.pt is null
      or st_dwithin(r.geom, c.pt, least(greatest(coalesce(p_rayon_m, 5000), 500), 20000))
    )
  order by distance_m nulls last, r.created_at desc
  limit 200;
$$;

-- ---------------------------------------------------------------------
-- RPC : un signalement précis (lien partagé), même terminé
--   select * from signalement_detail_v3('<uuid>');
-- ---------------------------------------------------------------------
drop function if exists signalement_detail_v3(uuid);
create or replace function signalement_detail_v3(p_id uuid)
returns table (
  id uuid,
  type report_type,
  lat double precision,
  lng double precision,
  photo_url text,
  description text,
  niveau_risque text,
  lieu text,
  source_officielle text,
  relais_source text,
  confirmations int,
  infirmations int,
  created_at timestamptz,
  expires_at timestamptz,
  last_confirmed_at timestamptz,
  distance_m double precision,
  est_auteur boolean,
  mon_vote text,
  actif boolean,
  fin_annoncee date,
  resume_ia text,
  resume_ia_nb int
)
language sql
stable
security definer
set search_path = public, extensions
as $$
  with moi as (
    select vigie_cle_session() as cle
  )
  select
    r.id, r.type, r.lat, r.lng, r.photo_url, r.description, r.niveau_risque,
    r.lieu, r.source_officielle, r.relais_source, r.confirmations, r.infirmations,
    r.created_at, r.expires_at, r.last_confirmed_at,
    null::double precision as distance_m,
    coalesce(a.device_key = m.cle, false) as est_auteur,
    v.vote as mon_vote,
    (r.resolved_at is null and r.expires_at > now()) as actif,
    r.fin_annoncee,
    case when r.contenu_masque_at is null then r.resume_ia end as resume_ia,
    case when r.contenu_masque_at is null and r.resume_ia is not null then r.resume_ia_nb end as resume_ia_nb
  from reports r
  cross join moi m
  left join report_authors a on a.report_id = r.id
  left join report_votes v on v.report_id = r.id and v.device_key = m.cle
  where r.id = p_id
    and r.type::text <> 'sos'
$$;

-- ---------------------------------------------------------------------
-- RPC : mémoire du territoire — statistiques des 12 derniers mois autour
-- d'une position (ou sur toute la Calédonie si la position est nulle).
-- Les SOS sont exclus : ce sont des urgences de personnes, pas des
-- informations sur le territoire.
--   select statistiques_zone(-22.27, 166.45, 5000);
-- ---------------------------------------------------------------------
create or replace function statistiques_zone(
  p_lat double precision default null,
  p_lng double precision default null,
  p_rayon_m int default 5000
)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  with
    centre as (
      select case when p_lat is null or p_lng is null then null
                  else st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography end as pt
    ),
    debut as (
      select (date_trunc('month', timezone('Pacific/Noumea', now())) - interval '11 months') as mois
    ),
    zone as (
      select r.*, timezone('Pacific/Noumea', r.created_at) as local_at
      from reports r, centre c, debut d
      where r.type::text <> 'sos'
        and timezone('Pacific/Noumea', r.created_at) >= d.mois
        and (
          c.pt is null
          or st_dwithin(r.geom, c.pt, least(greatest(coalesce(p_rayon_m, 5000), 500), 20000))
        )
    ),
    mois as (
      select generate_series(d.mois, d.mois + interval '11 months', interval '1 month') as m
      from debut d
    )
  select jsonb_build_object(
    'total', (select count(*) from zone),
    'actifs', (select count(*) from zone where resolved_at is null and expires_at > now()),
    'par_type', coalesce(
      (select jsonb_object_agg(t, n) from (
         select type::text as t, count(*) as n from zone group by type
       ) x),
      '{}'::jsonb),
    'par_mois', (
      select jsonb_agg(jsonb_build_object(
               'mois', to_char(mo.m, 'YYYY-MM'),
               'total', (select count(*) from zone z where date_trunc('month', z.local_at) = mo.m),
               'inondations', (select count(*) from zone z
                               where date_trunc('month', z.local_at) = mo.m
                                 and z.type::text in ('inondation', 'meteo'))
             ) order by mo.m)
      from mois mo
    ),
    'recents', coalesce(
      (select jsonb_agg(e order by e->>'created_at' desc) from (
         select jsonb_build_object(
                  'id', z.id,
                  'type', z.type,
                  'lieu', z.lieu,
                  'created_at', z.created_at,
                  'confirmations', z.confirmations,
                  'actif', (z.resolved_at is null and z.expires_at > now())
                ) as e
         from zone z
         order by z.created_at desc
         limit 30
       ) x),
      '[]'::jsonb)
  );
$$;

-- ---------------------------------------------------------------------
-- RPC : relayer une info vue ailleurs (Facebook, radio, SMS…). Session
-- anonyme obligatoire.
--   select relayer_signalement_v3('inondation', -22.27, 166.58, 'facebook', 'Radier de la Coulée');
-- Seul le fait est enregistré (type, lieu, heure) : jamais le texte, le
-- nom de l'auteur ni la photo d'origine. Pas de limite de distance (la
-- personne n'est pas forcément sur place) : l'info apparaît « relayée, à
-- confirmer » tant que personne sur place ne l'a confirmée. Un relais ne
-- compte jamais comme une confirmation.
-- Retour : {"id": "...", "resultat": "relaye" | "existe_deja"}
-- ---------------------------------------------------------------------
create or replace function relayer_signalement_v3(
  p_type report_type,
  p_lat double precision,
  p_lng double precision,
  p_source text,
  p_lieu text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_key text := vigie_cle_session();
  v_point geography;
  v_existant uuid;
  v_rayon int;
  v_id uuid;
  v_lieu text := left(nullif(btrim(p_lieu), ''), 80);
begin
  if v_key is null then
    raise exception 'connexion_requise';
  end if;
  if p_type is null or p_type::text = 'sos' then
    raise exception 'type_invalide';
  end if;
  if p_source is null or p_source not in ('facebook', 'radio', 'sms', 'autre') then
    raise exception 'source_invalide';
  end if;
  if p_lat is null or p_lng is null or not vigie_dans_nc(p_lat, p_lng) then
    raise exception 'position_hors_nc';
  end if;

  perform vigie_limite_signalements(v_key);

  v_point := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;
  v_rayon := vigie_rayon_fusion_m(p_type);
  if v_rayon > 0 then
    select r.id into v_existant
    from reports r
    where r.type = p_type
      and r.resolved_at is null
      and r.expires_at > now()
      and st_dwithin(r.geom, v_point, v_rayon)
    order by st_distance(r.geom, v_point)
    limit 1;

    if v_existant is not null then
      return jsonb_build_object('id', v_existant, 'resultat', 'existe_deja');
    end if;
  end if;

  insert into reports (type, lat, lng, lieu, relais_source, expires_at)
  values (p_type, p_lat, p_lng, v_lieu, p_source, now() + vigie_duree_vie(p_type))
  returning id into v_id;

  insert into report_authors (report_id, device_key) values (v_id, v_key);

  return jsonb_build_object('id', v_id, 'resultat', 'relaye');
end;
$$;

-- ---------------------------------------------------------------------
-- Modération
--   - n'importe qui peut signaler un contenu (photo ou texte) ;
--   - à partir de vigie_seuil_masquage() téléphones différents, la photo
--     et la description sont masquées automatiquement (le fait — type,
--     lieu, heure — reste : une info fausse ou finie se traite par le vote
--     « C'est terminé ») ;
--   - à la main, dans l'éditeur SQL :
--       select vigie_masquer_contenu('<uuid>');   -- masquer
--       select vigie_retablir_contenu('<uuid>');  -- annuler une erreur
--     et pour retirer tout un signalement de la carte :
--       update reports set resolved_at = now(), expires_at = now() where id = '<uuid>';
-- ---------------------------------------------------------------------

-- ⚠️ Doit rester aligné sur FLAG_HIDE_THRESHOLD dans lib/types.ts.
create or replace function vigie_seuil_masquage()
returns int
language sql
immutable
set search_path = public
as $$
  select 2;
$$;

create or replace function vigie_masquer_contenu(
  p_report_id uuid,
  p_raison text default 'moderation'
)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_report reports%rowtype;
begin
  select * into v_report from reports where id = p_report_id for update;
  if not found then
    raise exception 'signalement_introuvable';
  end if;

  if v_report.photo_url is not null or v_report.description is not null then
    insert into report_contenu_masque (report_id, photo_url, description, raison)
    values (p_report_id, v_report.photo_url, v_report.description, p_raison)
    on conflict (report_id) do update
      set photo_url = coalesce(excluded.photo_url, report_contenu_masque.photo_url),
          description = coalesce(excluded.description, report_contenu_masque.description),
          raison = excluded.raison,
          masque_at = now();
  end if;

  -- Même sans contenu à retirer, la décision est notée : un doublon
  -- fusionné plus tard ne pourra pas rajouter de photo ni de texte. Le
  -- résumé automatique part aussi (il peut reprendre le texte en cause) ;
  -- il sera refait si le contenu est rétabli.
  update reports
  set photo_url = null,
      description = null,
      resume_ia = null,
      resume_ia_nb = null,
      resume_ia_version = null,
      contenu_masque_at = coalesce(contenu_masque_at, now())
  where id = p_report_id;

  return v_report.photo_url is not null or v_report.description is not null;
end;
$$;

create or replace function vigie_retablir_contenu(p_report_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_masque report_contenu_masque%rowtype;
begin
  select * into v_masque from report_contenu_masque where report_id = p_report_id;

  update reports
  set photo_url = coalesce(photo_url, v_masque.photo_url),
      description = coalesce(description, v_masque.description),
      contenu_masque_at = null
  where id = p_report_id;
  if not found then
    return false;
  end if;

  delete from report_contenu_masque where report_id = p_report_id;
  delete from report_flags where report_id = p_report_id;
  -- Le résumé automatique, retiré au masquage, est refait.
  perform vigie_demander_resume(p_report_id);
  return true;
end;
$$;

-- ---------------------------------------------------------------------
-- RPC : signaler un contenu qui pose problème. Session anonyme obligatoire.
--   select signaler_contenu_v3('<uuid>', 'donnee_personnelle');
-- Motifs : donnee_personnelle (visage, plaque, nom, téléphone…),
-- inapproprie (insulte, accusation, image choquante), hors_sujet (pas une
-- info sur la route).
-- Retour : {"resultat": "enregistre" | "deja_signale" | "masque", "masque": bool}
-- ---------------------------------------------------------------------
create or replace function signaler_contenu_v3(
  p_report_id uuid,
  p_motif text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_key text := vigie_cle_session();
  v_report reports%rowtype;
  v_auteur text;
  v_nb int;
begin
  if v_key is null then
    raise exception 'connexion_requise';
  end if;
  if p_motif is null or p_motif not in ('donnee_personnelle', 'inapproprie', 'hors_sujet') then
    raise exception 'motif_invalide';
  end if;

  -- Garde-fou : 10 signalements de contenu par heure et par session.
  if (
    select count(*) from report_flags
    where device_key = v_key and created_at > now() - interval '1 hour'
  ) >= 10 then
    raise exception 'trop_de_signalements';
  end if;

  select * into v_report from reports where id = p_report_id for update;
  if not found then
    raise exception 'signalement_introuvable';
  end if;
  if v_report.type::text = 'sos' then
    raise exception 'type_invalide';
  end if;

  select device_key into v_auteur from report_authors where report_id = p_report_id;
  if v_auteur = v_key then
    raise exception 'propre_signalement';
  end if;

  insert into report_flags (report_id, device_key, motif)
  values (p_report_id, v_key, p_motif)
  on conflict (report_id, device_key) do nothing;
  if not found then
    return jsonb_build_object('resultat', 'deja_signale', 'masque', v_report.contenu_masque_at is not null);
  end if;

  select count(*) into v_nb from report_flags where report_id = p_report_id;
  if v_report.contenu_masque_at is null and v_nb >= vigie_seuil_masquage() then
    perform vigie_masquer_contenu(p_report_id, 'signalements');
    return jsonb_build_object('resultat', 'masque', 'masque', true);
  end if;

  return jsonb_build_object('resultat', 'enregistre', 'masque', v_report.contenu_masque_at is not null);
end;
$$;

-- ---------------------------------------------------------------------
-- Écran de modération (/moderation dans l'appli)
-- Chaque modérateur a un code personnel (16 caractères au moins) ; la
-- base n'en garde que l'empreinte. Dans l'éditeur SQL :
--   select vigie_ajouter_moderateur('Patrice', '<code>');   -- ajouter / changer le code
--   select vigie_retirer_moderateur('Patrice');             -- retirer l'accès
--   select * from moderation_journal order by created_at desc;  -- qui a fait quoi
-- ---------------------------------------------------------------------
create table if not exists moderateurs (
  nom text primary key check (char_length(nom) between 1 and 40),
  code_hash text not null unique,
  actif boolean not null default true,
  created_at timestamptz not null default now(),
  derniere_utilisation timestamptz
);

create table if not exists moderation_journal (
  id bigint generated always as identity primary key,
  moderateur text not null,
  report_id uuid,
  action text not null,
  detail text,
  created_at timestamptz not null default now()
);
create index if not exists moderation_journal_created_idx
  on moderation_journal (created_at desc);

-- ---------------------------------------------------------------------
-- Périmètres des communes partenaires (décision de Patrice du 10/11/2026)
--   Un modérateur peut être limité à un périmètre (ex. la Ville du
--   Mont-Dore) : il ne voit et ne modère que les signalements de ce
--   périmètre, et ses annonces ne vont qu'aux téléphones de ce périmètre.
--   Sans périmètre (perimetre_id nul) : toute la Calédonie, comme avant
--   (équipe Vigie NC). Réservé à l'équipe : chiffres, erreurs, essai de
--   l'IA, alarme de sécurité et « Effacer (essai) ».
--   Le périmètre est un cercle (centre + rayon de 1 à 60 km), comme les
--   zones d'alerte. Un périmètre encore utilisé ne peut pas être supprimé :
--   sinon ses modérateurs passeraient à toute la Calédonie. Changer son
--   centre ou son rayon déclenche l'alarme de sécurité.
--   Dans l'éditeur SQL :
--     select vigie_ajouter_perimetre('mont-dore', 'Ville du Mont-Dore', -22.2312, 166.5262, 12);
--     select vigie_ajouter_agent('Mont-Dore Sécurité', '<code>', 'mont-dore');
--     select vigie_limiter_moderateur('Mont-Dore Sécurité', null);  -- toute la NC
-- ---------------------------------------------------------------------
create table if not exists perimetres (
  id text primary key check (id ~ '^[a-z0-9][a-z0-9-]{1,39}$'),
  nom text not null check (char_length(nom) between 2 and 60),
  lat double precision not null,
  lng double precision not null,
  rayon_m int not null check (rayon_m between 1000 and 60000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table moderateurs add column if not exists perimetre_id text
  references perimetres(id) on update cascade;

-- Périmètre d'un modérateur (nul = toute la Calédonie ; fonction interne).
create or replace function vigie_perimetre_moderateur(p_nom text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select perimetre_id from moderateurs where nom = p_nom;
$$;

-- Le périmètre tel que l'appli l'affiche (nul si pas de périmètre).
create or replace function vigie_perimetre_json(p_perimetre text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('id', p.id, 'nom', p.nom, 'lat', p.lat, 'lng', p.lng, 'rayon_m', p.rayon_m)
  from perimetres p
  where p.id = p_perimetre;
$$;

-- Un point est-il dans le périmètre ? Nul = toute la Calédonie : oui.
create or replace function vigie_dans_perimetre(p_perimetre text, p_lat double precision, p_lng double precision)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select p_perimetre is null
      or exists (
        select 1 from perimetres p
        where p.id = p_perimetre
          and p_lat is not null and p_lng is not null
          and st_dwithin(st_setsrid(st_makepoint(p.lng, p.lat), 4326)::geography,
                         st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
                         p.rayon_m)
      );
$$;

-- Une zone d'alerte (lieu + rayon) touche-t-elle le périmètre ? Sert à
-- choisir les abonnés qui reçoivent l'annonce d'une commune.
create or replace function vigie_zone_touche_perimetre(
  p_perimetre text, p_lat double precision, p_lng double precision, p_rayon_m int
)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select p_perimetre is null
      or exists (
        select 1 from perimetres p
        where p.id = p_perimetre
          and p_lat is not null and p_lng is not null
          and st_dwithin(st_setsrid(st_makepoint(p.lng, p.lat), 4326)::geography,
                         st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
                         p.rayon_m + greatest(coalesce(p_rayon_m, 0), 0))
      );
$$;

-- Créer ou changer un périmètre (éditeur SQL seulement).
create or replace function vigie_ajouter_perimetre(
  p_id text, p_nom text, p_lat double precision, p_lng double precision, p_rayon_km numeric
)
returns text
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_lat is null or p_lng is null or not vigie_dans_nc(p_lat, p_lng) then
    raise exception 'position_hors_nc';
  end if;
  if p_rayon_km is null or p_rayon_km < 1 or p_rayon_km > 60 then
    raise exception 'perimetre_rayon_invalide';
  end if;
  insert into perimetres (id, nom, lat, lng, rayon_m)
  values (lower(btrim(p_id)), btrim(p_nom), p_lat, p_lng, round(p_rayon_km * 1000)::int)
  on conflict (id) do update
    set nom = excluded.nom, lat = excluded.lat, lng = excluded.lng,
        rayon_m = excluded.rayon_m, updated_at = now();
  return 'ok';
end;
$$;

-- Limiter un modérateur à un périmètre, ou le remettre sur toute la
-- Calédonie (p_perimetre nul). Éditeur SQL seulement.
create or replace function vigie_limiter_moderateur(p_nom text, p_perimetre text)
returns text
language plpgsql
security definer
set search_path = public
as $$
begin
  update moderateurs set perimetre_id = p_perimetre where nom = p_nom;
  if not found then
    raise exception 'moderateur_introuvable';
  end if;
  return coalesce(p_perimetre, 'toute la Calédonie');
end;
$$;

create or replace function vigie_code_moderation(p_code text)
returns text
language sql
immutable
set search_path = public, extensions
as $$
  select encode(digest('vigie-mod:' || p_code, 'sha256'), 'hex');
$$;

create or replace function vigie_ajouter_moderateur(p_nom text, p_code text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if p_code is null or char_length(p_code) < 16 then
    raise exception 'code_trop_court';
  end if;
  insert into moderateurs (nom, code_hash)
  values (btrim(p_nom), vigie_code_moderation(p_code))
  on conflict (nom) do update set code_hash = excluded.code_hash, actif = true;
  return 'ok';
end;
$$;

-- Agent d'une commune : modérateur créé directement avec son périmètre
-- (jamais un instant sur toute la Calédonie). Éditeur SQL seulement.
create or replace function vigie_ajouter_agent(p_nom text, p_code text, p_perimetre text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if p_code is null or char_length(p_code) < 16 then
    raise exception 'code_trop_court';
  end if;
  if p_perimetre is null or not exists (select 1 from perimetres where id = p_perimetre) then
    raise exception 'perimetre_introuvable';
  end if;
  insert into moderateurs (nom, code_hash, perimetre_id)
  values (btrim(p_nom), vigie_code_moderation(p_code), p_perimetre)
  on conflict (nom) do update
    set code_hash = excluded.code_hash, actif = true, perimetre_id = excluded.perimetre_id;
  return 'ok';
end;
$$;

create or replace function vigie_retirer_moderateur(p_nom text)
returns text
language sql
security definer
set search_path = public
as $$
  update moderateurs set actif = false where nom = p_nom returning 'ok';
$$;

-- Vérifie le code et renvoie le nom du modérateur (fonction interne).
create or replace function vigie_moderateur(p_code text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
begin
  if p_code is not null and char_length(p_code) >= 16 then
    update moderateurs
    set derniere_utilisation = now()
    where code_hash = vigie_code_moderation(p_code) and actif
    returning nom into v_nom;
  end if;
  -- Pas d'attente (pg_sleep) en cas d'erreur : avec des codes de 16
  -- caractères au moins, deviner est impossible, et une attente offrirait
  -- un moyen simple de bloquer toutes les connexions de la base.
  if v_nom is null then
    raise exception 'code_invalide';
  end if;
  return v_nom;
end;
$$;

-- Comme vigie_moderateur, mais refuse un agent de commune (périmètre) :
-- chiffres, erreurs, essai de l'IA, alarme de sécurité (fonction interne).
create or replace function vigie_moderateur_equipe(p_code text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
begin
  v_nom := vigie_moderateur(p_code);
  if vigie_perimetre_moderateur(v_nom) is not null then
    raise exception 'reserve_equipe';
  end if;
  return v_nom;
end;
$$;

-- RPC : vérifier un code (connexion à l'écran de modération). L'appareil
-- devient un appareil de l'équipe : il ne compte plus dans les chiffres.
-- « perimetre » : nul pour l'équipe (toute la Calédonie), sinon la commune.
create or replace function moderation_verifier(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
begin
  v_nom := vigie_moderateur(p_code);
  perform vigie_noter_appareil_equipe();
  return jsonb_build_object(
    'nom', v_nom,
    'perimetre', vigie_perimetre_json(vigie_perimetre_moderateur(v_nom))
  );
end;
$$;

-- RPC : liste à modérer
--   'signales' : signalés ou masqués, 30 derniers jours, et chantiers en
--                cours que des usagers disent terminés
--   'recents'  : tous les signalements des dernières 48 h (sauf SOS)
--   'travaux'  : travaux en cours ou terminés depuis moins de 7 jours
--                (pour fixer ou changer la date de fin d'un chantier)
--   'historique' : tout ce qui a été publié depuis le début (sauf SOS),
--                du plus récent au plus ancien, 300 au plus (pour effacer
--                les essais, décision de Patrice du 06/11/2026)
-- Le contenu masqué reste visible ici (et seulement ici) pour juger.
-- Agent d'une commune : seulement les signalements de son périmètre.
create or replace function moderation_liste(p_code text, p_filtre text default 'signales')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_res jsonb;
  v_perimetre text;
  v_centre geography;
  v_rayon int;
begin
  v_perimetre := vigie_perimetre_moderateur(vigie_moderateur(p_code));
  if v_perimetre is not null then
    select st_setsrid(st_makepoint(p.lng, p.lat), 4326)::geography, p.rayon_m
      into v_centre, v_rayon
      from perimetres p where p.id = v_perimetre;
  end if;

  select coalesce(jsonb_agg(to_jsonb(t) - 'tri' order by t.tri desc), '[]'::jsonb)
  into v_res
  from (
    select
      r.id, r.type, r.lieu, r.created_at, r.expires_at, r.resolved_at,
      (r.resolved_at is null and r.expires_at > now()) as actif,
      r.description, r.photo_url,
      r.contenu_masque_at as masque_at,
      m.description as description_masquee,
      m.photo_url as photo_masquee,
      r.source_officielle, r.relais_source, r.confirmations, r.infirmations,
      r.fin_annoncee,
      r.resume_ia, r.resume_ia_nb,
      coalesce(f.nb, 0) as nb_signalements,
      coalesce(f.motifs, '{}'::jsonb) as motifs,
      case when p_filtre = 'historique' then r.created_at
           else coalesce(f.dernier, r.contenu_masque_at, r.created_at) end as tri
    from reports r
    left join report_contenu_masque m on m.report_id = r.id
    left join lateral (
      select sum(g.n)::int as nb, max(g.dernier) as dernier, jsonb_object_agg(g.motif, g.n) as motifs
      from (
        select motif, count(*)::int as n, max(created_at) as dernier
        from report_flags
        where report_id = r.id
        group by motif
      ) g
    ) f on true
    where case
      when p_filtre = 'recents' then
        r.created_at > now() - interval '48 hours' and r.type::text <> 'sos'
      when p_filtre = 'travaux' then
        r.type::text = 'travaux' and r.expires_at > now() - interval '7 days'
      when p_filtre = 'historique' then
        r.type::text <> 'sos'
      else
        ((coalesce(f.nb, 0) > 0 or r.contenu_masque_at is not null)
          and r.created_at > now() - interval '30 days')
        or (r.fin_annoncee is not null and r.infirmations > 0
            and r.resolved_at is null and r.expires_at > now())
    end
      and (v_perimetre is null or st_dwithin(r.geom, v_centre, v_rayon))
    order by tri desc
    limit case when p_filtre = 'historique' then 300 else 100 end
  ) t;

  return v_res;
end;
$$;

-- RPC : agir sur un signalement
--   masquer / retablir : photo et texte
--   ignorer            : « c'est OK », efface les signalements de contenu
--   retirer            : enlève le signalement de la carte
--   verifier / deverifier : niveau « Vérifié » (p_valeur = la source)
--   effacer            : supprime DÉFINITIVEMENT un essai (onglet
--                        « Historique ») : carte, historique, mémoire de
--                        zone, chiffres. Votes, témoignages, alertes
--                        envoyées partent avec lui (on delete cascade) ;
--                        la photo est effacée par la purge des 7 jours.
--                        Le journal garde le type, le lieu et la date.
create or replace function moderation_action(
  p_code text,
  p_report_id uuid,
  p_action text,
  p_valeur text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
  v_source text := left(nullif(btrim(p_valeur), ''), 60);
  v_perimetre text;
begin
  v_nom := vigie_moderateur(p_code);
  if not exists (select 1 from reports where id = p_report_id) then
    raise exception 'signalement_introuvable';
  end if;
  -- Agent d'une commune : seulement dans son périmètre, et jamais « Effacer ».
  v_perimetre := vigie_perimetre_moderateur(v_nom);
  if v_perimetre is not null then
    if not exists (select 1 from reports r
                   where r.id = p_report_id and vigie_dans_perimetre(v_perimetre, r.lat, r.lng)) then
      raise exception 'hors_perimetre';
    end if;
    if p_action = 'effacer' then
      raise exception 'reserve_equipe';
    end if;
  end if;

  if p_action = 'masquer' then
    perform vigie_masquer_contenu(p_report_id, 'moderation');
  elsif p_action = 'retablir' then
    perform vigie_retablir_contenu(p_report_id);
  elsif p_action = 'ignorer' then
    delete from report_flags where report_id = p_report_id;
  elsif p_action = 'retirer' then
    update reports
    set resolved_at = coalesce(resolved_at, now()),
        expires_at = least(expires_at, now())
    where id = p_report_id;
  elsif p_action = 'verifier' then
    if v_source is null then
      raise exception 'source_manquante';
    end if;
    update reports set source_officielle = v_source where id = p_report_id;
  elsif p_action = 'deverifier' then
    -- Un chantier perd aussi sa date de fin : il redevient un signalement
    -- ordinaire, qui s'efface sans nouvelle confirmation.
    update reports
    set source_officielle = null,
        expires_at = case when fin_annoncee is null then expires_at
                          else least(expires_at, now() + vigie_duree_vie(type)) end,
        fin_annoncee = null
    where id = p_report_id;
  elsif p_action = 'effacer' then
    select left(r.type::text || ' · ' || coalesce(r.lieu, 'lieu inconnu') || ' · '
                || to_char(timezone('Pacific/Noumea', r.created_at), 'DD/MM/YYYY HH24:MI'), 200)
      into v_source
      from reports r where r.id = p_report_id;
    -- Encore sur la carte : les téléphones de la zone rechargent tout de
    -- suite (même signal sans contenu que trg_vigie_signal).
    insert into vigie_signal (cellule_lat, cellule_lng)
    select round(r.lat::numeric, 1)::real, round(r.lng::numeric, 1)::real
      from reports r
     where r.id = p_report_id and r.resolved_at is null and r.expires_at > now();
    delete from reports where id = p_report_id;
  else
    raise exception 'action_invalide';
  end if;

  insert into moderation_journal (moderateur, report_id, action, detail)
  values (v_nom, p_report_id, p_action, v_source);

  return jsonb_build_object('ok', true);
end;
$$;

-- RPC : chantier de longue durée (travaux seulement). La modération donne
-- la source (mairie, Province…) et la date de fin annoncée, au plus 6 mois
-- après aujourd'hui : le signalement devient « Vérifié » et reste sur la
-- carte jusqu'au soir de ce jour (heure de Nouméa), même s'il était déjà
-- effacé. Rappeler la fonction change la date.
create or replace function moderation_chantier(
  p_code text,
  p_report_id uuid,
  p_source text,
  p_fin date
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
  v_source text := left(nullif(btrim(p_source), ''), 60);
  v_type text;
  v_aujourdhui date := vigie_jour_local();
begin
  v_nom := vigie_moderateur(p_code);
  select type::text into v_type from reports where id = p_report_id;
  if v_type is null then
    raise exception 'signalement_introuvable';
  end if;
  if not exists (select 1 from reports r
                 where r.id = p_report_id
                   and vigie_dans_perimetre(vigie_perimetre_moderateur(v_nom), r.lat, r.lng)) then
    raise exception 'hors_perimetre';
  end if;
  if v_type <> 'travaux' then
    raise exception 'chantier_type_invalide';
  end if;
  if v_source is null then
    raise exception 'source_manquante';
  end if;
  if p_fin is null or p_fin < v_aujourdhui or p_fin > v_aujourdhui + vigie_chantier_jours_max() then
    raise exception 'chantier_date_invalide';
  end if;

  update reports
  set source_officielle = v_source,
      fin_annoncee = p_fin,
      -- minuit à la fin du jour annoncé, heure de Nouméa
      expires_at = (p_fin + 1)::timestamp at time zone 'Pacific/Noumea',
      resolved_at = null
  where id = p_report_id;

  insert into moderation_journal (moderateur, report_id, action, detail)
  values (v_nom, p_report_id, 'chantier', v_source || ' · jusqu''au ' || to_char(p_fin, 'DD/MM/YYYY'));

  return jsonb_build_object('ok', true, 'fin_annoncee', p_fin);
end;
$$;

-- ---------------------------------------------------------------------
-- Vigie NC Pro · publier un point officiel (écran /pro, décision de
-- Patrice du 08/12/2026). Une mairie (ou l'équipe) met elle-même un point
-- sur la carte, sans attendre qu'un habitant le signale. Il est tout de
-- suite « Vérifié · <source> ».
--   - code du modérateur obligatoire. Agent d'une commune : seulement dans
--     son périmètre, et la source est le nom de sa commune (choisie par la
--     base, jamais par l'écran). Équipe : source à écrire (60 caractères) ;
--   - même événement déjà signalé tout près (même type, rayon de fusion,
--     en cours) : il devient « Vérifié » au lieu d'un doublon ;
--   - durée : 1 à 168 heures (7 jours), ou date de fin pour des travaux
--     (comme moderation_chantier, 6 mois au plus). Les votes ne le
--     retirent pas (règle des vérifiés) : la mairie le retire ou le
--     prolonge (moderation_action 'retirer', moderation_prolonger) ;
--   - p_prevenir = false : pas de notification (notifie_at rempli sans
--     envoi). Sinon, un danger part en alerte comme tout danger vérifié ;
--   - 50 publications par 24 heures et par modérateur ; tout est noté dans
--     moderation_journal (action 'publier'). Le nom de l'agent n'est
--     jamais montré au public.
-- ---------------------------------------------------------------------
create or replace function vigie_pro_publications_max_jour()
returns int
language sql
immutable
set search_path = public
as $$ select 50 $$;

create or replace function moderation_publier_officiel(
  p_code text,
  p_type report_type,
  p_lat double precision,
  p_lng double precision,
  p_lieu text,
  p_description text default null,
  p_duree_h int default 24,
  p_fin date default null,
  p_prevenir boolean default true,
  p_source text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
  v_perimetre text;
  v_source text;
  v_lieu text := left(nullif(btrim(p_lieu), ''), 80);
  v_description text := nullif(btrim(p_description), '');
  v_expire timestamptz;
  v_aujourdhui date := vigie_jour_local();
  v_point geography;
  v_rayon int;
  v_existant uuid;
  v_id uuid;
  v_resultat text;
begin
  v_nom := vigie_moderateur(p_code);
  v_perimetre := vigie_perimetre_moderateur(v_nom);

  if p_type is null or p_type::text = 'sos' then
    raise exception 'type_invalide';
  end if;
  if p_lat is null or p_lng is null or not vigie_dans_nc(p_lat, p_lng) then
    raise exception 'position_hors_nc';
  end if;
  if not vigie_dans_perimetre(v_perimetre, p_lat, p_lng) then
    raise exception 'hors_perimetre';
  end if;
  if v_lieu is null or char_length(v_lieu) < 2 then
    raise exception 'lieu_manquant';
  end if;
  if v_description is not null and char_length(v_description) > 200 then
    raise exception 'description_trop_longue';
  end if;

  if v_perimetre is not null then
    select left(p.nom, 60) into v_source from perimetres p where p.id = v_perimetre;
  else
    v_source := left(nullif(btrim(p_source), ''), 60);
  end if;
  if v_source is null then
    raise exception 'source_manquante';
  end if;

  if p_fin is not null then
    if p_type::text <> 'travaux' then
      raise exception 'chantier_type_invalide';
    end if;
    if p_fin < v_aujourdhui or p_fin > v_aujourdhui + vigie_chantier_jours_max() then
      raise exception 'chantier_date_invalide';
    end if;
    -- minuit à la fin du jour annoncé, heure de Nouméa
    v_expire := (p_fin + 1)::timestamp at time zone 'Pacific/Noumea';
  else
    if p_duree_h is null or p_duree_h < 1 or p_duree_h > 168 then
      raise exception 'duree_invalide';
    end if;
    v_expire := now() + make_interval(hours => p_duree_h);
  end if;

  if (select count(*) from moderation_journal
      where moderateur = v_nom and action = 'publier'
        and created_at > now() - interval '24 hours') >= vigie_pro_publications_max_jour() then
    raise exception 'trop_de_publications';
  end if;

  -- Même événement déjà sur la carte tout près : il devient « Vérifié ».
  v_point := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;
  v_rayon := vigie_rayon_fusion_m(p_type);
  if v_rayon > 0 then
    select r.id into v_existant
    from reports r
    where r.type = p_type
      and r.resolved_at is null
      and r.expires_at > now()
      and st_dwithin(r.geom, v_point, v_rayon)
      and vigie_dans_perimetre(v_perimetre, r.lat, r.lng)
    order by st_distance(r.geom, v_point)
    limit 1;
  end if;

  if v_existant is not null then
    update reports
    set source_officielle = v_source,
        lieu = v_lieu,
        description = case when contenu_masque_at is null
                           then coalesce(v_description, description) else description end,
        expires_at = greatest(expires_at, v_expire),
        fin_annoncee = coalesce(p_fin, fin_annoncee),
        notifie_at = case when p_prevenir then notifie_at else coalesce(notifie_at, now()) end
    where id = v_existant;
    v_id := v_existant;
    v_resultat := 'verifie_existant';
  else
    insert into reports (type, lat, lng, lieu, description, source_officielle,
                         expires_at, fin_annoncee, notifie_at)
    values (p_type, p_lat, p_lng, v_lieu, v_description, v_source,
            v_expire, p_fin, case when p_prevenir then null else now() end)
    returning id into v_id;
    v_resultat := 'cree';
  end if;

  insert into moderation_journal (moderateur, report_id, action, detail)
  values (v_nom, v_id, 'publier',
          left(v_source || ' · ' || p_type::text || ' · ' || v_lieu
               || case when p_prevenir then '' else ' · sans alerte' end, 200));

  return jsonb_build_object('id', v_id, 'resultat', v_resultat, 'source', v_source,
                            'expires_at', (select expires_at from reports where id = v_id));
end;
$$;

-- Points « Vérifié » de la commune (toute la Calédonie pour l'équipe) :
-- en cours, ou finis depuis moins de 24 heures. « publie » : mis sur la
-- carte depuis l'Espace Pro (sinon : signalement d'habitant vérifié).
create or replace function moderation_publications(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_perimetre text;
  v_res jsonb;
begin
  v_perimetre := vigie_perimetre_moderateur(vigie_moderateur(p_code));
  select coalesce(jsonb_agg(to_jsonb(t) - 'tri' order by t.tri desc), '[]'::jsonb)
  into v_res
  from (
    select r.id, r.type, r.lieu, r.description, r.source_officielle,
           r.created_at, r.expires_at, r.fin_annoncee, r.lat, r.lng,
           (r.resolved_at is null and r.expires_at > now()) as actif,
           r.confirmations, r.infirmations,
           exists (select 1 from moderation_journal j
                   where j.report_id = r.id and j.action = 'publier') as publie,
           ((r.resolved_at is null and r.expires_at > now())::int::text
             || to_char(r.created_at, 'YYYYMMDDHH24MISS')) as tri
    from reports r
    where r.source_officielle is not null
      and r.type::text <> 'sos'
      and (r.resolved_at is null and r.expires_at > now()
           or r.expires_at > now() - interval '24 hours')
      and vigie_dans_perimetre(v_perimetre, r.lat, r.lng)
    order by tri desc
    limit 100
  ) t;
  return v_res;
end;
$$;

-- Prolonger un point « Vérifié » (pas les chantiers : leur date de fin se
-- change avec moderation_chantier). Le remet sur la carte s'il venait de
-- finir. 1 à 168 heures à partir de maintenant.
create or replace function moderation_prolonger(p_code text, p_report_id uuid, p_duree_h int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
  v_report reports%rowtype;
begin
  v_nom := vigie_moderateur(p_code);
  select * into v_report from reports where id = p_report_id;
  if not found then
    raise exception 'signalement_introuvable';
  end if;
  if not vigie_dans_perimetre(vigie_perimetre_moderateur(v_nom), v_report.lat, v_report.lng) then
    raise exception 'hors_perimetre';
  end if;
  if v_report.source_officielle is null then
    raise exception 'non_verifie';
  end if;
  if v_report.fin_annoncee is not null then
    raise exception 'chantier_type_invalide';
  end if;
  if p_duree_h is null or p_duree_h < 1 or p_duree_h > 168 then
    raise exception 'duree_invalide';
  end if;

  update reports
  set expires_at = now() + make_interval(hours => p_duree_h),
      resolved_at = null
  where id = p_report_id;

  insert into moderation_journal (moderateur, report_id, action, detail)
  values (v_nom, p_report_id, 'prolonger', p_duree_h || ' h');

  return jsonb_build_object('ok', true, 'expires_at', now() + make_interval(hours => p_duree_h));
end;
$$;

-- ---------------------------------------------------------------------
-- Alertes (notifications sur le téléphone)
--   - chaque téléphone abonné choisit UN lieu (arrondi à ~1 km : seul ce
--     point est gardé, sans lien avec l'empreinte du téléphone) et un
--     rayon de 1, 3, 5 ou 10 km (1 km : lieu arrondi à ~100 m, sinon le
--     rayon n'aurait pas de sens ; décision de Patrice du 08/12/2026) ;
--   - un danger (accident, route coupée, inondation, feu, danger, météo)
--     déclenche une alerte quand une 2e personne le confirme ou qu'il est
--     vérifié par une source officielle, une seule fois ;
--   - la base prévient le serveur d'envoi (/api/notifier sur Vercel) via
--     pg_net ; le serveur demande la liste des destinataires avec un
--     secret partagé, puis envoie les notifications ;
--   - au plus 5 alertes par heure et par téléphone.
-- Configuration (une fois, dans l'éditeur SQL) :
--   insert into vigie_config (cle, valeur) values
--     ('notif_url', 'https://vigie-nc.com/api/notifier'),
--     ('notif_secret', '<même valeur que NOTIF_SECRET sur Vercel>'),
--     ('photo_host', '<ref du projet>.supabase.co')
--   on conflict (cle) do update set valeur = excluded.valeur;
-- ---------------------------------------------------------------------
create table if not exists vigie_config (
  cle text primary key,
  valeur text not null
);

create table if not exists push_abonnements (
  id uuid primary key default gen_random_uuid(),
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  lat double precision not null,
  lng double precision not null,
  rayon_km int not null check (rayon_km in (1, 3, 5, 10)),
  nom text check (nom is null or char_length(nom) <= 30),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- Table déjà créée avant le rayon de 1 km : contrainte remise à jour.
alter table push_abonnements drop constraint if exists push_abonnements_rayon_km_check;
alter table push_abonnements add constraint push_abonnements_rayon_km_check
  check (rayon_km in (1, 3, 5, 10));

create table if not exists push_envois (
  report_id uuid not null references reports(id) on delete cascade,
  abonnement_id uuid not null references push_abonnements(id) on delete cascade,
  sent_at timestamptz not null default now(),
  primary key (report_id, abonnement_id)
);
create index if not exists push_envois_abonnement_idx on push_envois (abonnement_id, sent_at desc);

-- Services d'envoi des navigateurs acceptés (Google, Mozilla, Apple,
-- Microsoft) : on n'envoie jamais rien vers une autre adresse.
create or replace function vigie_endpoint_valide(p_endpoint text)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p_endpoint is not null
     and char_length(p_endpoint) <= 1000
     and p_endpoint ~ '^https://(fcm\.googleapis\.com|([a-z0-9-]+\.)*push\.services\.mozilla\.com|web\.push\.apple\.com|([a-z0-9-]+\.)*notify\.windows\.com)/';
$$;

-- Nouvelles inscriptions aux alertes acceptées par heure, pour toute la
-- base (revue de sécurité du 11/11/2026) : des milliers de faux abonnements
-- ralentiraient l'envoi des vraies alertes. 300 par défaut, clé
-- abonnements_max_heure de vigie_config (5 à 5000). Changer de lieu ou de
-- rayon n'est jamais compté.
create or replace function vigie_abonnements_max_heure()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select least(greatest(coalesce(
    (select case when valeur ~ '^[0-9]{1,4}$' then valeur::int end
     from vigie_config where cle = 'abonnements_max_heure'),
    300), 5), 5000);
$$;

-- RPC : s'abonner (ou changer de lieu / rayon) depuis ce téléphone
create or replace function notif_abonner(
  p_endpoint text,
  p_p256dh text,
  p_auth text,
  p_lat double precision,
  p_lng double precision,
  p_rayon_km int,
  p_nom text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  -- Clés d'un vrai abonnement du navigateur (base64 « url ») : p256dh =
  -- 65 octets (87 caractères), auth = 16 octets (22 caractères).
  if not vigie_endpoint_valide(p_endpoint)
     or p_p256dh is null or p_p256dh !~ '^[A-Za-z0-9_-]{80,100}={0,2}$'
     or p_auth is null or p_auth !~ '^[A-Za-z0-9_-]{16,32}={0,2}$' then
    raise exception 'abonnement_invalide';
  end if;
  if p_lat is null or p_lng is null or not vigie_dans_nc(p_lat, p_lng) then
    raise exception 'position_hors_nc';
  end if;
  if p_rayon_km is null or p_rayon_km not in (1, 3, 5, 10) then
    raise exception 'rayon_invalide';
  end if;
  if not exists (select 1 from push_abonnements where endpoint = p_endpoint)
     and (select count(*) from push_abonnements where created_at > now() - interval '1 hour')
         >= vigie_abonnements_max_heure() then
    raise exception 'abonnements_trop';
  end if;

  insert into push_abonnements (endpoint, p256dh, auth, lat, lng, rayon_km, nom)
  values (
    p_endpoint, p_p256dh, p_auth,
    -- ~1 km d'arrondi ; ~100 m pour un rayon de 1 km
    round(p_lat::numeric, case when p_rayon_km = 1 then 3 else 2 end)::double precision,
    round(p_lng::numeric, case when p_rayon_km = 1 then 3 else 2 end)::double precision,
    p_rayon_km,
    left(nullif(btrim(p_nom), ''), 30)
  )
  on conflict (endpoint) do update
    set p256dh = excluded.p256dh,
        auth = excluded.auth,
        lat = excluded.lat,
        lng = excluded.lng,
        rayon_km = excluded.rayon_km,
        nom = excluded.nom,
        updated_at = now();

  return jsonb_build_object('ok', true);
end;
$$;

-- RPC : réglage actuel de ce téléphone (nul s'il n'est pas abonné)
create or replace function notif_mon_abonnement(p_endpoint text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('lat', lat, 'lng', lng, 'rayon_km', rayon_km, 'nom', nom)
  from push_abonnements
  where endpoint = p_endpoint;
$$;

-- RPC : se désabonner
create or replace function notif_desabonner(p_endpoint text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from push_abonnements where endpoint = p_endpoint;
  return jsonb_build_object('ok', true);
end;
$$;

-- Vérifie le secret partagé avec le serveur d'envoi (fonction interne)
create or replace function vigie_secret_notif_ok(p_secret text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_secret text;
begin
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  -- Pas d'attente en cas d'erreur (voir vigie_moderateur) : le secret fait
  -- 48 caractères, impossible à deviner.
  if v_secret is null or p_secret is null or p_secret <> v_secret then
    return false;
  end if;
  return true;
end;
$$;

-- RPC (serveur d'envoi) : destinataires d'une alerte. Les envois sont
-- notés tout de suite : une même alerte n'est jamais envoyée deux fois.
-- Destinataires : les abonnés dont la zone contient le danger, et ceux dont
-- le trajet favori passe à moins de 300 m pendant l'heure de leur trajet
-- (de 30 min avant à 1 h après le départ ; voir « Trajet favori » plus bas).
create or replace function notif_destinataires(p_secret text, p_report_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_report reports%rowtype;
  v_res jsonb;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  select * into v_report from reports where id = p_report_id;
  if not found then
    raise exception 'signalement_introuvable';
  end if;

  with zone as (
    select a.id,
           st_distance(st_setsrid(st_makepoint(a.lng, a.lat), 4326)::geography, v_report.geom) as distance_m
    from push_abonnements a
    where st_dwithin(st_setsrid(st_makepoint(a.lng, a.lat), 4326)::geography, v_report.geom, a.rayon_km * 1000)
  ),
  trajet as (
    select t.abonnement_id as id, d.sens,
           round(st_linelocatepoint(t.geom::geometry, v_report.geom::geometry) * t.longueur_m) as position_m,
           t.longueur_m
    from push_trajets t
    cross join lateral (
      -- le départ le plus proche de maintenant, s'il est dans la plage
      select x.sens from vigie_trajet_departs(t.jours, t.aller, t.retour, now()) x
      where now() between x.depart - make_interval(mins => vigie_trajet_avance_min())
                      and x.depart + make_interval(mins => vigie_trajet_apres_min())
      order by abs(extract(epoch from now() - x.depart))
      limit 1
    ) d
    where st_dwithin(t.geom, v_report.geom, vigie_trajet_couloir_m())
  ),
  cibles as (
    select a.id, a.endpoint, a.p256dh, a.auth, a.nom, z.distance_m,
           tr.id is not null as sur_trajet, tr.sens, tr.position_m, tr.longueur_m
    from push_abonnements a
    left join zone z on z.id = a.id
    left join trajet tr on tr.id = a.id
    where (z.id is not null or tr.id is not null)
      and not exists (
        select 1 from push_envois e where e.abonnement_id = a.id and e.report_id = p_report_id
      )
      and (
        select count(*) from push_envois e
        where e.abonnement_id = a.id and e.sent_at > now() - interval '1 hour'
      ) < 5
  ),
  notes as (
    -- trajet_at : annoncé sur le trajet (l'alerte « fin » suivra)
    insert into push_envois (report_id, abonnement_id, trajet_at)
    select p_report_id, id, case when sur_trajet then now() end from cibles
    returning abonnement_id
  )
  select jsonb_build_object(
    'report', jsonb_build_object(
      'id', v_report.id,
      'type', v_report.type,
      'lieu', v_report.lieu,
      'confirmations', v_report.confirmations,
      'source_officielle', v_report.source_officielle,
      'relais_source', v_report.relais_source,
      'niveau_risque', v_report.niveau_risque,
      'actif', (v_report.resolved_at is null and v_report.expires_at > now())
    ),
    'abonnements', coalesce(
      (select jsonb_agg(jsonb_build_object(
         'endpoint', c.endpoint, 'p256dh', c.p256dh, 'auth', c.auth,
         'nom', c.nom, 'distance_m', round(c.distance_m),
         'sur_trajet', c.sur_trajet, 'sens', c.sens,
         -- distance depuis le départ de ce trajet-là (aller ou retour)
         'depuis_depart_m', case when c.sens = 'retour' then c.longueur_m - c.position_m else c.position_m end
       )) from cibles c),
      '[]'::jsonb)
  ) into v_res;

  return v_res;
end;
$$;

-- RPC (serveur d'envoi) : abonnements qui ne marchent plus (téléphone
-- changé, notifications coupées…) → supprimés.
create or replace function notif_echecs(p_secret text, p_endpoints text[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nb int;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  delete from push_abonnements where endpoint = any(p_endpoints);
  get diagnostics v_nb = row_count;
  return jsonb_build_object('supprimes', v_nb);
end;
$$;

-- Déclencheur : un danger confirmé (2e personne) ou vérifié prévient le
-- serveur d'envoi, une seule fois. Sans configuration ou sans pg_net, il
-- ne fait rien (et réessaiera au prochain changement du signalement).
create or replace function vigie_signal_notification()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_url text;
  v_secret text;
begin
  if new.notifie_at is not null
     or new.type::text not in ('accident', 'route_coupee', 'inondation', 'feu', 'danger', 'meteo')
     or new.resolved_at is not null
     or new.expires_at <= now()
     or new.created_at < now() - interval '6 hours'
     or not (new.confirmations >= 1 or new.source_officielle is not null) then
    return new;
  end if;

  select valeur into v_url from vigie_config where cle = 'notif_url';
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_url is null or v_secret is null then
    return new;
  end if;

  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('report_id', new.id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-vigie-secret', v_secret),
      timeout_milliseconds := 15000
    );
    new.notifie_at := now();
  exception when others then
    -- pg_net absent ou en panne : pas d'alerte cette fois, rien ne bloque.
    null;
  end;
  return new;
end;
$$;

drop trigger if exists trg_vigie_notification on reports;
create trigger trg_vigie_notification
before insert or update on reports
for each row execute function vigie_signal_notification();

-- ---------------------------------------------------------------------
-- Alarme de sécurité : les téléphones des modérateurs qui l'ont activée
-- (écran /moderation) sont prévenus dès que la liste des modérateurs
-- change : ajout, code changé, accès retiré ou rétabli, renommage,
-- suppression, liste vidée. Les connexions (derniere_utilisation) ne
-- comptent pas.
--   - l'inscription d'un téléphone ne dépend pas de l'état du modérateur :
--     si quelqu'un retire l'accès de Patrice, Patrice est quand même prévenu ;
--   - chaque changement est aussi noté dans moderation_journal ;
--   - envoi par /api/alerte-securite (même secret que les alertes routières ;
--     adresse = notif_url avec /api/alerte-securite au bout, ou la clé
--     'securite_url' de vigie_config si elle existe).
-- Limite : quelqu'un qui a la main sur le compte Supabase peut aussi couper
-- l'alarme. Elle sert à être prévenu tout de suite, pas à bloquer.
-- Arrêter l'alarme d'un ancien modérateur (éditeur SQL) :
--   delete from moderation_alertes where moderateur = 'Nom';
-- ---------------------------------------------------------------------
create table if not exists moderation_alertes (
  id uuid primary key default gen_random_uuid(),
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  moderateur text not null,
  created_at timestamptz not null default now()
);

-- RPC : activer l'alarme sur ce téléphone (5 téléphones par modérateur au plus)
create or replace function moderation_alertes_activer(
  p_code text,
  p_endpoint text,
  p_p256dh text,
  p_auth text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
begin
  v_nom := vigie_moderateur_equipe(p_code);
  if not vigie_endpoint_valide(p_endpoint)
     or p_p256dh is null or char_length(p_p256dh) > 200
     or p_auth is null or char_length(p_auth) > 100 then
    raise exception 'abonnement_invalide';
  end if;

  insert into moderation_alertes (endpoint, p256dh, auth, moderateur)
  values (p_endpoint, p_p256dh, p_auth, v_nom)
  on conflict (endpoint) do update
    set p256dh = excluded.p256dh,
        auth = excluded.auth,
        moderateur = excluded.moderateur,
        created_at = now();

  delete from moderation_alertes
  where moderateur = v_nom
    and id not in (
      select id from moderation_alertes
      where moderateur = v_nom
      order by created_at desc
      limit 5
    );

  return jsonb_build_object('ok', true);
end;
$$;

-- RPC : l'alarme est-elle active sur ce téléphone ?
create or replace function moderation_alertes_etat(p_code text, p_endpoint text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform vigie_moderateur_equipe(p_code);
  return jsonb_build_object(
    'active', exists (select 1 from moderation_alertes where endpoint = p_endpoint)
  );
end;
$$;

-- RPC : couper l'alarme sur ce téléphone
create or replace function moderation_alertes_desactiver(p_code text, p_endpoint text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform vigie_moderateur_equipe(p_code);
  delete from moderation_alertes where endpoint = p_endpoint;
  return jsonb_build_object('ok', true);
end;
$$;

-- RPC (serveur d'envoi) : téléphones à prévenir
create or replace function moderation_alertes_destinataires(p_secret text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  return coalesce(
    (select jsonb_agg(jsonb_build_object('endpoint', endpoint, 'p256dh', p256dh, 'auth', auth))
     from moderation_alertes),
    '[]'::jsonb);
end;
$$;

-- RPC (serveur d'envoi) : téléphones qui ne répondent plus → retirés
create or replace function moderation_alertes_echecs(p_secret text, p_endpoints text[])
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nb int;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  delete from moderation_alertes where endpoint = any(p_endpoints);
  get diagnostics v_nb = row_count;
  return jsonb_build_object('supprimes', v_nb);
end;
$$;

-- Note un changement dans le journal et prévient le serveur d'envoi
-- (fonction interne). Sans configuration ou sans pg_net, il note seulement.
create or replace function vigie_envoyer_alarme(p_evenement text, p_nom text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_url text;
  v_secret text;
begin
  insert into moderation_journal (moderateur, report_id, action, detail)
  values ('Supabase', null, 'moderateurs_' || p_evenement, left(p_nom, 85));

  select valeur into v_url from vigie_config where cle = 'securite_url';
  if v_url is null then
    select regexp_replace(valeur, '/api/notifier/?$', '/api/alerte-securite')
    into v_url from vigie_config where cle = 'notif_url';
    if v_url !~ '/api/alerte-securite$' then
      v_url := null;
    end if;
  end if;
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_url is null or v_secret is null then
    return;
  end if;

  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('evenement', p_evenement, 'nom', p_nom),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-vigie-secret', v_secret),
      timeout_milliseconds := 15000
    );
  exception when others then
    -- pg_net absent ou en panne : le changement reste noté dans le journal.
    null;
  end;
end;
$$;

-- Nom du périmètre pour l'alarme (« toute la Calédonie » si nul).
create or replace function vigie_nom_perimetre(p_perimetre text)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select nom from perimetres where id = p_perimetre), 'toute la Calédonie');
$$;

-- Déclencheur de la table moderateurs. Un périmètre changé (agent d'une
-- commune remis sur toute la Calédonie, par exemple) déclenche aussi
-- l'alarme : c'est un changement de droits.
create or replace function vigie_alarme_moderateurs()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_evenement text;
  v_nom text;
begin
  if tg_op = 'TRUNCATE' then
    v_evenement := 'vidage';
  elsif tg_op = 'INSERT' then
    v_evenement := 'ajout';
    v_nom := new.nom || coalesce(' (' || (select nom from perimetres where id = new.perimetre_id) || ')', '');
  elsif tg_op = 'DELETE' then
    v_evenement := 'suppression';
    v_nom := old.nom;
  elsif old.nom is distinct from new.nom then
    v_evenement := 'renomme';
    v_nom := old.nom || ' → ' || new.nom;
  elsif old.actif and not new.actif then
    v_evenement := 'retrait';
    v_nom := new.nom;
  elsif new.actif and not old.actif then
    v_evenement := 'retabli';
    v_nom := new.nom;
  elsif old.perimetre_id is distinct from new.perimetre_id then
    v_evenement := 'perimetre';
    v_nom := new.nom || ' → ' || vigie_nom_perimetre(new.perimetre_id)
             || case when old.code_hash is distinct from new.code_hash then ', code changé' else '' end;
  elsif old.code_hash is distinct from new.code_hash then
    v_evenement := 'code';
    v_nom := new.nom;
  else
    return null;
  end if;

  perform vigie_envoyer_alarme(v_evenement, v_nom);
  return null;
end;
$$;

drop trigger if exists trg_vigie_alarme_moderateurs on moderateurs;
create trigger trg_vigie_alarme_moderateurs
after insert or delete on moderateurs
for each row execute function vigie_alarme_moderateurs();

drop trigger if exists trg_vigie_alarme_moderateurs_maj on moderateurs;
create trigger trg_vigie_alarme_moderateurs_maj
after update of nom, code_hash, actif, perimetre_id on moderateurs
for each row
when (old.nom is distinct from new.nom
      or old.code_hash is distinct from new.code_hash
      or old.actif is distinct from new.actif
      or old.perimetre_id is distinct from new.perimetre_id)
execute function vigie_alarme_moderateurs();

-- Déclencheur de la table perimetres : centre ou rayon changé alors qu'un
-- modérateur l'utilise = ses droits changent.
create or replace function vigie_alarme_perimetres()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if exists (select 1 from moderateurs where perimetre_id = new.id) then
    perform vigie_envoyer_alarme(
      'perimetre',
      new.nom || ' : ' || to_char(new.rayon_m / 1000.0, 'FM990.0') || ' km autour de '
        || to_char(new.lat, 'FM990.0000') || ', ' || to_char(new.lng, 'FM990.0000'));
  end if;
  return null;
end;
$$;

drop trigger if exists trg_vigie_alarme_perimetres on perimetres;
create trigger trg_vigie_alarme_perimetres
after update of lat, lng, rayon_m on perimetres
for each row
when (old.lat is distinct from new.lat
      or old.lng is distinct from new.lng
      or old.rayon_m is distinct from new.rayon_m)
execute function vigie_alarme_perimetres();

drop trigger if exists trg_vigie_alarme_moderateurs_vidage on moderateurs;
create trigger trg_vigie_alarme_moderateurs_vidage
after truncate on moderateurs
for each statement execute function vigie_alarme_moderateurs();

-- ---------------------------------------------------------------------
-- Chiffres d'utilisation (écran /moderation, onglet « Chiffres »)
--   Comptage INTERNE et anonyme, sans cookie ni outil extérieur :
--   - à l'ouverture de l'appli, puis toutes les 2 minutes tant qu'elle est
--     affichée, le téléphone appelle vigie_presence() avec sa session
--     anonyme. La base note le jour (heure de Nouméa) et l'heure de la
--     dernière activité, sous l'empreinte de la session : jamais d'adresse
--     IP, jamais de position ;
--   - ce détail par téléphone est effacé après 35 jours (de quoi calculer
--     les actifs du mois et la fidélité) ; il ne reste ensuite que les
--     totaux par jour (vigie_stats_jour) ;
--   - la provenance d'un NOUVEAU visiteur (lien ?src=affiche, ?src=partage…)
--     est comptée par jour et par provenance, sans lien avec le téléphone ;
--   - seuls les modérateurs lisent ces totaux (moderation_statistiques).
-- Un « appareil » = un navigateur : sur iPhone, l'appli de l'écran
-- d'accueil compte à part de Safari.
-- ---------------------------------------------------------------------
create table if not exists vigie_activite (
  cle text not null,
  jour date not null,
  derniere_vue timestamptz not null default now(),
  primary key (cle, jour)
);
create index if not exists vigie_activite_vue_idx on vigie_activite (derniere_vue);
create index if not exists vigie_activite_jour_idx on vigie_activite (jour);

-- Premier et dernier jour de chaque appareil : sert seulement à savoir si
-- un visiteur est nouveau. Effacé après 90 jours sans visite (comme les
-- sessions anonymes).
create table if not exists vigie_visiteurs (
  cle text primary key,
  premier_jour date not null,
  dernier_jour date not null
);

-- Nouveaux visiteurs par jour et par provenance (aucun lien avec un appareil)
create table if not exists vigie_sources_jour (
  jour date not null,
  source text not null check (source ~ '^[a-z0-9_-]{1,30}$'),
  nouveaux int not null default 0,
  primary key (jour, source)
);

-- Totaux par jour, gardés pour l'historique
create table if not exists vigie_stats_jour (
  jour date primary key,
  actifs int not null default 0,
  nouveaux int not null default 0,
  max_simultanes int not null default 0
);

-- Appareils de l'équipe (décision de Patrice du 06/11/2026) : jamais
-- comptés dans les chiffres. Un appareil y entre quand on ouvre l'écran
-- /moderation avec un code valide (moderation_verifier) ; ce qui avait
-- déjà été compté pour lui est alors retiré (vigie_noter_appareil_equipe).
-- Empreinte de la session seulement, comme vigie_activite. Quelques
-- lignes, effacées après 1 an sans passage en modération.
create table if not exists vigie_appareils_equipe (
  cle text primary key,
  ajoute_at timestamptz not null default now(),
  derniere_vue timestamptz not null default now()
);

-- Jour calendaire à Nouméa
create or replace function vigie_jour_local(p_t timestamptz default now())
returns date
language sql
stable
set search_path = public
as $$
  select (timezone('Pacific/Noumea', p_t))::date;
$$;

-- RPC : « ce téléphone utilise l'appli ». Session anonyme obligatoire ;
-- sans session, rien n'est compté. Au plus une écriture par minute.
--   select vigie_presence('affiche');
create or replace function vigie_presence(p_source text default null)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_key text := vigie_cle_session();
  v_jour date := vigie_jour_local();
  v_source text := lower(btrim(coalesce(p_source, '')));
  v_vue timestamptz;
  v_nouveau boolean;
  v_simultanes int;
begin
  if v_key is null then
    return;
  end if;
  -- Appareil de l'équipe : jamais compté
  if exists (select 1 from vigie_appareils_equipe where cle = v_key) then
    return;
  end if;

  select derniere_vue into v_vue
  from vigie_activite
  where cle = v_key and jour = v_jour;
  if v_vue is not null and v_vue > now() - interval '60 seconds' then
    return;
  end if;

  insert into vigie_activite (cle, jour, derniere_vue)
  values (v_key, v_jour, now())
  on conflict (cle, jour) do update set derniere_vue = excluded.derniere_vue;

  v_nouveau := not exists (select 1 from vigie_visiteurs where cle = v_key);
  insert into vigie_visiteurs (cle, premier_jour, dernier_jour)
  values (v_key, v_jour, v_jour)
  on conflict (cle) do update set dernier_jour = excluded.dernier_jour;

  if v_nouveau then
    if v_source !~ '^[a-z0-9_-]{1,30}$' then
      v_source := 'direct';
    end if;
    insert into vigie_sources_jour (jour, source, nouveaux)
    values (v_jour, v_source, 1)
    on conflict (jour, source) do update set nouveaux = vigie_sources_jour.nouveaux + 1;
    insert into vigie_stats_jour (jour, nouveaux)
    values (v_jour, 1)
    on conflict (jour) do update set nouveaux = vigie_stats_jour.nouveaux + 1;
  end if;

  -- Record du jour : appareils actifs dans les 5 dernières minutes
  select count(*) into v_simultanes
  from vigie_activite
  where jour >= v_jour - 1 and derniere_vue > now() - interval '5 minutes';
  insert into vigie_stats_jour (jour, max_simultanes)
  values (v_jour, v_simultanes)
  on conflict (jour) do update
    set max_simultanes = greatest(vigie_stats_jour.max_simultanes, excluded.max_simultanes);
end;
$$;

-- Cet appareil appartient à l'équipe (appelé par moderation_verifier, code
-- déjà vérifié) : il n'est plus compté, et ce qui l'avait été est retiré
-- — ses jours d'activité (actifs, fidélité, courbe) et, s'il avait été
-- compté comme nouveau, un nouveau de son premier jour. Ni sa provenance
-- (comptée sans lien avec l'appareil) ni les records passés ne peuvent
-- être corrigés.
create or replace function vigie_noter_appareil_equipe()
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_key text := vigie_cle_session();
  v_nouveau boolean;
  v_premier date;
begin
  if v_key is null then
    return;
  end if;
  insert into vigie_appareils_equipe (cle) values (v_key)
  on conflict (cle) do update set derniere_vue = now()
  returning (xmax = 0) into v_nouveau;
  if not v_nouveau then
    return;
  end if;

  -- Jours déjà rangés en totaux : un actif de moins (la purge de nuit
  -- recalcule les jours encore détaillés, pas ceux où il était seul).
  update vigie_stats_jour s
     set actifs = greatest(s.actifs - 1, 0)
    from vigie_activite a
   where a.cle = v_key and a.jour = s.jour;
  delete from vigie_activite where cle = v_key;

  delete from vigie_visiteurs where cle = v_key
  returning premier_jour into v_premier;
  if v_premier is not null then
    update vigie_stats_jour
       set nouveaux = greatest(nouveaux - 1, 0)
     where jour = v_premier;
  end if;
end;
$$;

-- RPC : chiffres pour l'écran de modération (code du modérateur vérifié).
-- Uniquement des totaux : aucune liste d'appareils.
create or replace function moderation_statistiques(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_jour date := vigie_jour_local();
  v_res jsonb;
begin
  perform vigie_moderateur_equipe(p_code);

  with
    jours as (
      select d::date as jour
      from generate_series((v_jour - 29)::timestamp, v_jour::timestamp, interval '1 day') as d
    ),
    actifs_jour as (
      select jour, count(*)::int as n
      from vigie_activite
      where jour > v_jour - 30
      group by jour
    ),
    sig as (
      select r.*, vigie_jour_local(r.created_at) as jour
      from reports r
      where r.created_at > now() - interval '31 days'
        and r.type::text <> 'sos'
    ),
    sig_jour as (
      select jour, count(*)::int as n from sig group by jour
    ),
    premiere_confirmation as (
      select extract(epoch from (min(v.created_at) - s.created_at)) / 60 as minutes
      from sig s
      join report_votes v on v.report_id = s.id and v.vote = 'present'
      where s.created_at > now() - interval '30 days'
      group by s.id, s.created_at
    ),
    avant as (
      select distinct cle from vigie_activite where jour between v_jour - 14 and v_jour - 8
    ),
    apres as (
      select distinct cle from vigie_activite where jour between v_jour - 7 and v_jour - 1
    )
  select jsonb_build_object(
    'maintenant', (select count(*) from vigie_activite
                   where jour >= v_jour - 1 and derniere_vue > now() - interval '5 minutes'),
    'aujourdhui', (select count(*) from vigie_activite where jour = v_jour),
    'semaine', (select count(distinct cle) from vigie_activite where jour > v_jour - 7),
    'mois', (select count(distinct cle) from vigie_activite where jour > v_jour - 30),
    'nouveaux_mois', coalesce((select sum(nouveaux) from vigie_stats_jour where jour > v_jour - 30), 0),
    'visiteurs_total', coalesce((select sum(nouveaux) from vigie_stats_jour), 0),
    'debut', (select min(jour) from vigie_stats_jour),
    'record', (select jsonb_build_object('nombre', max_simultanes, 'jour', jour)
               from vigie_stats_jour
               where max_simultanes > 0
               order by max_simultanes desc, jour desc
               limit 1),
    'fidelite', jsonb_build_object(
      'base', (select count(*) from avant),
      'revenus', (select count(*) from avant where cle in (select cle from apres))
    ),
    'signalements', jsonb_build_object(
      'aujourdhui', (select count(*) from sig where jour = v_jour),
      'semaine', (select count(*) from sig where created_at > now() - interval '7 days'),
      'mois', (select count(*) from sig where created_at > now() - interval '30 days'),
      'confirmes_mois', (select count(*) from sig
                         where created_at > now() - interval '30 days'
                           and (confirmations >= 1 or source_officielle is not null)),
      'delai_confirmation_min', (select round(percentile_cont(0.5) within group (order by minutes::double precision))
                                 from premiere_confirmation),
      'votes_mois', (select count(*) from report_votes where updated_at > now() - interval '30 days')
    ),
    'abonnes_alertes', (select count(*) from push_abonnements),
    'abonnes_trajet', (select count(*) from push_trajets),
    'appareils_equipe', (select count(*) from vigie_appareils_equipe),
    'sources', coalesce((
      select jsonb_agg(jsonb_build_object('source', source, 'nouveaux', n) order by n desc, source)
      from (
        select source, sum(nouveaux)::int as n
        from vigie_sources_jour
        where jour > v_jour - 30
        group by source
      ) x), '[]'::jsonb),
    'courbe', (
      select jsonb_agg(jsonb_build_object(
               'jour', j.jour,
               'actifs', coalesce(a.n, st.actifs, 0),
               'signalements', coalesce(sj.n, 0),
               'max_simultanes', coalesce(st.max_simultanes, 0)
             ) order by j.jour)
      from jours j
      left join actifs_jour a on a.jour = j.jour
      left join sig_jour sj on sj.jour = j.jour
      left join vigie_stats_jour st on st.jour = j.jour
    )
  ) into v_res;

  return v_res;
end;
$$;

-- ---------------------------------------------------------------------
-- Trajet favori (maison → travail…) : un par téléphone abonné aux alertes
--   - l'itinéraire est calculé une fois (/api/itineraire : service OSRM sur
--     les données OpenStreetMap, appelé par notre serveur, rien n'est
--     gardé), puis le téléphone retire les 500 premiers et derniers mètres
--     (ni la maison ni le travail ne sont envoyés) et simplifie la ligne.
--     Seule cette ligne est gardée ici, rattachée à l'abonnement aux alertes
--     (sans lien avec l'empreinte du téléphone), effacée avec lui ;
--   - jours de la semaine et heures de départ (aller, retour) ;
--   - couloir de 300 m de chaque côté de la ligne (vigie_trajet_couloir_m) ;
--   - 30 min avant chaque départ (vigie_trajet_avance_min) : un point des
--     dangers confirmés sur le trajet, seulement s'il y en a (pg_cron
--     toutes les 5 min → vigie_trajets_appeler → /api/trajet →
--     trajet_avant_depart) ;
--   - de 30 min avant à 1 h après un départ (vigie_trajet_apres_min) : un
--     danger qui devient confirmé sur le trajet part en alerte, même hors
--     de la zone d'alerte (notif_destinataires) ;
--   - « fin d'alerte » (trajet ET zone d'alerte) : un danger annoncé dans
--     les 12 h et déclaré terminé (votes, auteur ou modération) prévient les
--     téléphones qui l'ont reçu (déclencheur trg_vigie_fin_alerte →
--     /api/notifier avec fin = true → notif_fin_destinataires). Un danger
--     qui s'efface seul (durée de vie dépassée) ne déclenche rien : personne
--     n'a dit qu'il était fini ;
--   - option « tout est calme » (push_trajets.calme) : le point « avant
--     départ » part aussi quand aucun danger confirmé n'est signalé ;
--   - mémoire des inondations le long du trajet (trajet_memoire_inondations) :
--     les endroits signalés inondés ces 12 derniers mois, et s'il pleut en ce
--     moment près de la route (inondation ou météo signalée à 10 km).
-- Le point sur le trajet à l'ouverture de l'appli (trajet_signalements)
-- n'enregistre rien : le téléphone envoie sa ligne, la base répond.
-- Adresse de /api/trajet : notif_url avec /api/trajet au bout, ou la clé
-- 'trajet_url' de vigie_config. Même secret que les alertes.
-- ⚠️ Couloir, avance, délai et limites alignés sur TRAJET_* de lib/trajet.ts.
-- ---------------------------------------------------------------------
create table if not exists push_trajets (
  abonnement_id uuid primary key references push_abonnements(id) on delete cascade,
  geom geography(linestring, 4326) not null,
  longueur_m int not null,
  -- jours choisis : bit 0 = lundi … bit 6 = dimanche
  jours int not null check (jours between 1 and 127),
  aller time,
  retour time,
  -- dernier jour où le point « avant départ » a été fait
  verifie_aller date,
  verifie_retour date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint push_trajets_un_depart check (aller is not null or retour is not null)
);
create index if not exists push_trajets_geom_idx on push_trajets using gist (geom);
-- « Tout est calme » : point avant départ même sans danger (au choix)
alter table push_trajets add column if not exists calme boolean not null default false;

-- Envoi d'alerte : annoncé au titre du trajet (heure), « fin » partie (heure)
alter table push_envois add column if not exists trajet_at timestamptz;
alter table push_envois add column if not exists fin_envoyee_at timestamptz;

-- Calculs d'itinéraire demandés (les services OSRM gratuits ne doivent pas
-- être abusés à travers nous) : empreinte de la session, effacée après
-- 24 heures par la purge.
create table if not exists vigie_itineraire_appels (
  id bigint generated always as identity primary key,
  device_key text not null,
  created_at timestamptz not null default now()
);
create index if not exists vigie_itineraire_appels_idx on vigie_itineraire_appels (device_key, created_at);
create index if not exists vigie_itineraire_appels_created_idx on vigie_itineraire_appels (created_at);

-- Couloir surveillé de chaque côté du trajet (TRAJET_COULOIR_M)
create or replace function vigie_trajet_couloir_m()
returns int
language sql
immutable
set search_path = public
as $$
  select 300;
$$;

-- Point « avant départ » : tant de minutes avant (TRAJET_AVANCE_MIN)
create or replace function vigie_trajet_avance_min()
returns int
language sql
immutable
set search_path = public
as $$
  select 30;
$$;

-- Alertes du trajet jusqu'à tant de minutes après le départ (TRAJET_APRES_MIN)
create or replace function vigie_trajet_apres_min()
returns int
language sql
immutable
set search_path = public
as $$
  select 60;
$$;

-- Ligne d'un trajet à partir de [[lat, lng], …] envoyé par le téléphone :
-- 2 à 500 points, tous en Nouvelle-Calédonie, de 100 m à 450 km
-- (TRAJET_POINTS_MAX, TRAJET_LONGUEUR_MIN_M / _MAX_M).
create or replace function vigie_trajet_ligne(p_points jsonb)
returns geography
language plpgsql
immutable
set search_path = public, extensions
as $$
declare
  v_ligne geography;
  v_long double precision;
begin
  if p_points is null or jsonb_typeof(p_points) <> 'array' then
    raise exception 'trajet_invalide';
  end if;
  if jsonb_array_length(p_points) < 2 or jsonb_array_length(p_points) > 500 then
    raise exception 'trajet_invalide';
  end if;
  -- CASE : chaque test n'est fait que si le précédent est passé
  if exists (
    select 1 from jsonb_array_elements(p_points) e
    where case
            when jsonb_typeof(e) <> 'array' then true
            when jsonb_array_length(e) <> 2 then true
            when jsonb_typeof(e->0) <> 'number' or jsonb_typeof(e->1) <> 'number' then true
            else false
          end
  ) then
    raise exception 'trajet_invalide';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_points) e
    where not vigie_dans_nc((e->>0)::double precision, (e->>1)::double precision)
  ) then
    raise exception 'trajet_hors_nc';
  end if;

  select st_setsrid(
           st_makeline(array_agg(st_makepoint((e->>1)::double precision, (e->>0)::double precision) order by i)),
           4326)::geography
    into v_ligne
  from jsonb_array_elements(p_points) with ordinality as t(e, i);

  v_long := st_length(v_ligne);
  if v_long is null or v_long < 100 or v_long > 450000 then
    raise exception 'trajet_longueur';
  end if;
  return v_ligne;
end;
$$;

-- « HH:MM » → heure (nul si vide)
create or replace function vigie_trajet_heure(p_heure text)
returns time
language plpgsql
immutable
set search_path = public
as $$
begin
  if p_heure is null or btrim(p_heure) = '' then
    return null;
  end if;
  if btrim(p_heure) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    raise exception 'trajet_heure';
  end if;
  return btrim(p_heure)::time;
end;
$$;

-- Départs d'un trajet la veille, le jour et le lendemain de p_t (jours
-- choisis seulement), en heure exacte : un départ à 0 h 10 se prépare dès
-- 23 h 40 la veille.
create or replace function vigie_trajet_departs(
  p_jours int,
  p_aller time,
  p_retour time,
  p_t timestamptz default now()
)
returns table (sens text, jour date, depart timestamptz)
language sql
stable
set search_path = public
as $$
  select s.sens, d.jour, (d.jour + s.heure) at time zone 'Pacific/Noumea'
  from (values ('aller', p_aller), ('retour', p_retour)) as s(sens, heure)
  cross join (select vigie_jour_local(p_t) + k as jour from generate_series(-1, 1) as k) as d
  where s.heure is not null
    and ((p_jours >> (extract(isodow from d.jour)::int - 1)) & 1) = 1;
$$;

-- Points « avant départ » à faire maintenant : départ dans les 30 min, pas
-- encore fait pour ce jour-là.
create or replace function vigie_trajets_dus(p_t timestamptz default now())
returns table (abonnement_id uuid, sens text, jour date, depart timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select t.abonnement_id, d.sens, d.jour, d.depart
  from push_trajets t
  cross join lateral vigie_trajet_departs(t.jours, t.aller, t.retour, p_t) as d
  where p_t >= d.depart - make_interval(mins => vigie_trajet_avance_min())
    and p_t < d.depart
    and (case d.sens when 'aller' then t.verifie_aller else t.verifie_retour end) is distinct from d.jour;
$$;

-- RPC : enregistrer (ou remplacer) le trajet de ce téléphone. Il faut être
-- abonné aux alertes : le trajet est rattaché à l'abonnement.
--   p_points : [[lat, lng], …] sans les extrémités (voir plus haut)
--   p_jours  : bit 0 = lundi … bit 6 = dimanche (31 = lundi à vendredi)
--   p_aller, p_retour : heure de départ « HH:MM », au moins une des deux
--   p_calme  : point avant départ même quand tout est calme
-- (p_calme ajouté : l'ancienne version à 5 paramètres est supprimée avant.)
drop function if exists trajet_enregistrer(text, jsonb, int, text, text);
create or replace function trajet_enregistrer(
  p_endpoint text,
  p_points jsonb,
  p_jours int,
  p_aller text default null,
  p_retour text default null,
  p_calme boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_ab uuid;
  v_ligne geography;
  v_aller time;
  v_retour time;
  v_long int;
begin
  select id into v_ab from push_abonnements where endpoint = p_endpoint;
  if v_ab is null then
    raise exception 'alertes_inactives';
  end if;
  v_ligne := vigie_trajet_ligne(p_points);
  if p_jours is null or p_jours < 1 or p_jours > 127 then
    raise exception 'trajet_jours';
  end if;
  v_aller := vigie_trajet_heure(p_aller);
  v_retour := vigie_trajet_heure(p_retour);
  if v_aller is null and v_retour is null then
    raise exception 'trajet_heure';
  end if;
  v_long := round(st_length(v_ligne))::int;

  insert into push_trajets (abonnement_id, geom, longueur_m, jours, aller, retour, calme)
  values (v_ab, v_ligne, v_long, p_jours, v_aller, v_retour, coalesce(p_calme, false))
  on conflict (abonnement_id) do update
    set geom = excluded.geom,
        longueur_m = excluded.longueur_m,
        jours = excluded.jours,
        aller = excluded.aller,
        retour = excluded.retour,
        calme = excluded.calme,
        -- heure changée : le point « avant départ » peut repartir aujourd'hui
        verifie_aller = case when push_trajets.aller is not distinct from excluded.aller
                             then push_trajets.verifie_aller end,
        verifie_retour = case when push_trajets.retour is not distinct from excluded.retour
                              then push_trajets.verifie_retour end,
        updated_at = now();

  return jsonb_build_object('ok', true, 'longueur_m', v_long);
end;
$$;

-- RPC : trajet enregistré pour ce téléphone (nul s'il n'y en a pas)
create or replace function trajet_mon(p_endpoint text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'jours', t.jours,
    'aller', left(t.aller::text, 5),
    'retour', left(t.retour::text, 5),
    'longueur_m', t.longueur_m,
    'calme', t.calme
  )
  from push_trajets t
  join push_abonnements a on a.id = t.abonnement_id
  where a.endpoint = p_endpoint;
$$;

-- RPC : effacer le trajet de ce téléphone (les alertes de zone restent)
create or replace function trajet_supprimer(p_endpoint text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from push_trajets t
  using push_abonnements a
  where a.id = t.abonnement_id and a.endpoint = p_endpoint;
  return jsonb_build_object('ok', true);
end;
$$;

-- RPC : signalements en cours le long d'un trajet (point à l'ouverture de
-- l'appli). Rien n'est enregistré. Mêmes colonnes que
-- signalements_proches_v3 (distance_m nulle : la distance à la position
-- n'a pas de sens ici), plus position_m = distance depuis le début de la
-- ligne envoyée. Jamais de SOS.
--   select * from trajet_signalements('[[-22.30, 166.55], [-22.24, 166.61]]');
create or replace function trajet_signalements(p_points jsonb)
returns table (
  id uuid,
  type report_type,
  lat double precision,
  lng double precision,
  photo_url text,
  description text,
  niveau_risque text,
  lieu text,
  source_officielle text,
  relais_source text,
  confirmations int,
  infirmations int,
  created_at timestamptz,
  expires_at timestamptz,
  last_confirmed_at timestamptz,
  distance_m double precision,
  est_auteur boolean,
  mon_vote text,
  actif boolean,
  fin_annoncee date,
  resume_ia text,
  resume_ia_nb int,
  position_m double precision
)
language sql
stable
security definer
set search_path = public, extensions
as $$
  with
    moi as (
      select vigie_cle_session() as cle
    ),
    ligne as (
      select vigie_trajet_ligne(p_points) as g
    )
  select
    r.id, r.type, r.lat, r.lng, r.photo_url, r.description, r.niveau_risque,
    r.lieu, r.source_officielle, r.relais_source, r.confirmations, r.infirmations,
    r.created_at, r.expires_at, r.last_confirmed_at,
    null::double precision as distance_m,
    coalesce(a.device_key = m.cle, false) as est_auteur,
    v.vote as mon_vote,
    true as actif,
    r.fin_annoncee,
    case when r.contenu_masque_at is null then r.resume_ia end as resume_ia,
    case when r.contenu_masque_at is null and r.resume_ia is not null then r.resume_ia_nb end as resume_ia_nb,
    round(st_linelocatepoint(l.g::geometry, r.geom::geometry) * st_length(l.g)) as position_m
  from reports r
  cross join moi m
  cross join ligne l
  left join report_authors a on a.report_id = r.id
  left join report_votes v on v.report_id = r.id and v.device_key = m.cle
  where r.expires_at > now()
    and r.resolved_at is null
    and r.type::text <> 'sos'
    and st_dwithin(r.geom, l.g, vigie_trajet_couloir_m())
  order by position_m
  limit 100;
$$;

-- RPC : mémoire des inondations le long d'un trajet (ouvert à tous, rien
-- n'est enregistré) : les endroits du couloir signalés inondés ces 12
-- derniers mois, regroupés à ~400 m près (« fois » = jours différents), et
-- s'il pleut en ce moment près de la route (inondation ou météo signalée et
-- en cours à moins de 10 km de la ligne). Même mémoire que
-- statistiques_zone : tous les signalements d'inondation comptent.
--   select trajet_memoire_inondations('[[-22.30, 166.55], [-22.24, 166.61]]');
create or replace function trajet_memoire_inondations(p_points jsonb)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  with
    ligne as (
      select vigie_trajet_ligne(p_points) as g
    ),
    passes as (
      select r.id, r.geom, r.lat, r.lng, r.lieu, r.created_at,
             (r.resolved_at is null and r.expires_at > now()) as en_cours
      from reports r
      cross join ligne l
      where r.type::text = 'inondation'
        and r.created_at > now() - interval '12 months'
        and st_dwithin(r.geom, l.g, vigie_trajet_couloir_m())
    ),
    -- même endroit = rattaché au plus ancien signalement à moins de 400 m
    groupes as (
      select p.*,
             (select q.id from passes q
               where st_dwithin(q.geom, p.geom, 400)
               order by q.created_at, q.id
               limit 1) as ancre
      from passes p
    ),
    zones as (
      select
        (array_agg(g.lieu order by g.created_at desc) filter (where g.lieu is not null))[1] as lieu,
        avg(g.lat) as lat,
        avg(g.lng) as lng,
        count(distinct vigie_jour_local(g.created_at))::int as fois,
        max(g.created_at) as derniere,
        bool_or(g.en_cours) as en_cours
      from groupes g
      group by g.ancre
      order by 4 desc, 5 desc
      limit 10
    )
  select jsonb_build_object(
    'zones', coalesce((
      select jsonb_agg(jsonb_build_object(
               'lieu', z.lieu,
               'lat', z.lat,
               'lng', z.lng,
               'fois', z.fois,
               'derniere', z.derniere,
               'en_cours', z.en_cours,
               'position_m', round(st_linelocatepoint(l.g::geometry,
                               st_setsrid(st_makepoint(z.lng, z.lat), 4326)) * st_length(l.g))
             ) order by z.fois desc, z.derniere desc)
      from zones z
      cross join ligne l
    ), '[]'::jsonb),
    'pluie_en_cours', exists (
      select 1
      from reports r
      cross join ligne l
      where r.type::text in ('inondation', 'meteo')
        and r.resolved_at is null
        and r.expires_at > now()
        and st_dwithin(r.geom, l.g, 10000)
    )
  );
$$;

-- RPC (serveur, avec la session du téléphone) : un calcul d'itinéraire est
-- permis ? 20 par jour et par session, 300 par heure pour toute la base.
create or replace function trajet_itineraire_autoriser()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cle text := vigie_cle_session();
begin
  if v_cle is null then
    raise exception 'connexion_requise';
  end if;
  if (select count(*) from vigie_itineraire_appels
      where device_key = v_cle and created_at > now() - interval '24 hours') >= 20
     or (select count(*) from vigie_itineraire_appels
         where created_at > now() - interval '1 hour') >= 300 then
    raise exception 'itineraire_trop';
  end if;
  insert into vigie_itineraire_appels (device_key) values (v_cle);
  return jsonb_build_object('ok', true);
end;
$$;

-- RPC (serveur d'envoi, /api/trajet) : points « avant départ » à envoyer
-- maintenant. Chaque départ n'est traité qu'une fois par jour (même si
-- deux appels arrivent ensemble : la mise à jour verrouille la ligne).
-- Sont renvoyés les trajets avec au moins un danger confirmé, et ceux qui
-- ont demandé « tout est calme » (nb = 0, avec le nombre de signalements à
-- surveiller : travaux, trafic, dangers pas encore confirmés…).
create or replace function trajet_avant_depart(p_secret text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_du record;
  v_t push_trajets%rowtype;
  v_ab push_abonnements%rowtype;
  v_problemes jsonb;
  v_nb int;
  v_surveiller int;
  v_res jsonb := '[]'::jsonb;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;

  for v_du in select * from vigie_trajets_dus(now()) order by depart loop
    if v_du.sens = 'aller' then
      update push_trajets set verifie_aller = v_du.jour
       where abonnement_id = v_du.abonnement_id and verifie_aller is distinct from v_du.jour
      returning * into v_t;
    else
      update push_trajets set verifie_retour = v_du.jour
       where abonnement_id = v_du.abonnement_id and verifie_retour is distinct from v_du.jour
      returning * into v_t;
    end if;
    continue when not found;

    select count(*)::int,
           coalesce(jsonb_agg(jsonb_build_object(
             'id', p.id, 'type', p.type, 'lieu', p.lieu,
             'confirmations', p.confirmations,
             'source_officielle', p.source_officielle,
             'relais_source', p.relais_source,
             'depuis_depart_m', p.depuis_depart_m
           ) order by p.depuis_depart_m) filter (where p.rang <= 5), '[]'::jsonb)
      into v_nb, v_problemes
    from (
      select r.id, r.type, r.lieu, r.confirmations, r.source_officielle, r.relais_source,
             x.depuis_depart_m,
             row_number() over (order by x.depuis_depart_m) as rang
      from reports r
      cross join lateral (
        select round(case when v_du.sens = 'retour'
                          then (1 - st_linelocatepoint(v_t.geom::geometry, r.geom::geometry)) * v_t.longueur_m
                          else st_linelocatepoint(v_t.geom::geometry, r.geom::geometry) * v_t.longueur_m
                     end) as depuis_depart_m
      ) x
      where r.resolved_at is null
        and r.expires_at > now()
        and vigie_est_danger(r.type)
        and (r.confirmations >= 1 or r.source_officielle is not null)
        and st_dwithin(r.geom, v_t.geom, vigie_trajet_couloir_m())
    ) p;

    continue when v_nb = 0 and not v_t.calme;

    -- le reste : ni SOS, ni danger confirmé (déjà compté)
    select count(*)::int into v_surveiller
    from reports r
    where r.resolved_at is null
      and r.expires_at > now()
      and r.type::text <> 'sos'
      and not (vigie_est_danger(r.type) and (r.confirmations >= 1 or r.source_officielle is not null))
      and st_dwithin(r.geom, v_t.geom, vigie_trajet_couloir_m());

    -- noté comme annoncé sur le trajet : l'alerte « fin » suivra
    insert into push_envois (report_id, abonnement_id, trajet_at)
    select (e->>'id')::uuid, v_t.abonnement_id, now()
    from jsonb_array_elements(v_problemes) e
    on conflict (report_id, abonnement_id) do update set trajet_at = excluded.trajet_at;

    select * into v_ab from push_abonnements where id = v_t.abonnement_id;
    v_res := v_res || jsonb_build_array(jsonb_build_object(
      'endpoint', v_ab.endpoint, 'p256dh', v_ab.p256dh, 'auth', v_ab.auth,
      'sens', v_du.sens,
      'depart', v_du.depart,
      'jour', v_du.jour,
      'nb', v_nb,
      'surveiller', v_surveiller,
      'problemes', v_problemes
    ));
  end loop;

  return jsonb_build_object('trajets', v_res);
end;
$$;

-- Appelé par pg_cron toutes les 5 min : prévient /api/trajet s'il y a des
-- points « avant départ » à faire (sinon rien, pas d'appel pour rien).
create or replace function vigie_trajets_appeler()
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_url text;
  v_secret text;
begin
  if not exists (select 1 from vigie_trajets_dus(now())) then
    return;
  end if;
  select valeur into v_url from vigie_config where cle = 'trajet_url';
  if v_url is null then
    select regexp_replace(valeur, '/api/notifier/?$', '/api/trajet')
      into v_url from vigie_config where cle = 'notif_url';
    if v_url !~ '/api/trajet$' then
      v_url := null;
    end if;
  end if;
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_url is null or v_secret is null then
    return;
  end if;
  begin
    perform net.http_post(
      url := v_url,
      body := '{}'::jsonb,
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-vigie-secret', v_secret),
      timeout_milliseconds := 30000
    );
  exception when others then
    -- pg_net absent ou en panne : on réessaiera dans 5 min
    null;
  end;
end;
$$;

-- Déclencheur : un danger annoncé (zone d'alerte ou trajet, dans les 12 h)
-- vient d'être déclaré terminé → /api/notifier envoie la « fin d'alerte ».
-- (Remplace trg_vigie_fin_trajet, qui ne servait qu'aux trajets.)
drop trigger if exists trg_vigie_fin_trajet on reports;
drop function if exists vigie_signal_fin_trajet();
create or replace function vigie_signal_fin_alerte()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_url text;
  v_secret text;
begin
  if old.resolved_at is not null or new.resolved_at is null or not vigie_est_danger(new.type) then
    return new;
  end if;
  if not exists (
    select 1 from push_envois e
    where e.report_id = new.id
      and greatest(e.sent_at, coalesce(e.trajet_at, e.sent_at)) > now() - interval '12 hours'
      and e.fin_envoyee_at is null
  ) then
    return new;
  end if;
  select valeur into v_url from vigie_config where cle = 'notif_url';
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_url is null or v_secret is null then
    return new;
  end if;
  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('report_id', new.id, 'fin', true),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-vigie-secret', v_secret),
      timeout_milliseconds := 15000
    );
  exception when others then
    -- pg_net absent ou en panne : pas de « fin » cette fois, rien ne bloque
    null;
  end;
  return new;
end;
$$;

drop trigger if exists trg_vigie_fin_alerte on reports;
create trigger trg_vigie_fin_alerte
after update of resolved_at on reports
for each row execute function vigie_signal_fin_alerte();

-- RPC (serveur d'envoi) : destinataires de la « fin d'alerte » d'un danger
-- terminé (ceux qui l'ont reçu dans les 12 h, par leur zone ou leur trajet),
-- notés tout de suite (jamais deux fois).
create or replace function notif_fin_destinataires(p_secret text, p_report_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_report reports%rowtype;
  v_res jsonb;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  select * into v_report from reports where id = p_report_id;
  if not found then
    raise exception 'signalement_introuvable';
  end if;
  if v_report.resolved_at is null then
    -- toujours en cours : rien à annoncer
    return jsonb_build_object('report', jsonb_build_object('id', v_report.id), 'abonnements', '[]'::jsonb);
  end if;

  with cibles as (
    update push_envois e
       set fin_envoyee_at = now()
     where e.report_id = p_report_id
       and greatest(e.sent_at, coalesce(e.trajet_at, e.sent_at)) > now() - interval '12 hours'
       and e.fin_envoyee_at is null
    returning e.abonnement_id, e.trajet_at is not null as sur_trajet
  )
  select jsonb_build_object(
    'report', jsonb_build_object(
      'id', v_report.id,
      'type', v_report.type,
      'lieu', v_report.lieu
    ),
    'abonnements', coalesce(
      (select jsonb_agg(jsonb_build_object(
         'endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth,
         'nom', a.nom, 'sur_trajet', c.sur_trajet))
         from cibles c join push_abonnements a on a.id = c.abonnement_id),
      '[]'::jsonb)
  ) into v_res;

  return v_res;
end;
$$;

-- ---------------------------------------------------------------------
-- Purge (lancée chaque nuit, voir en bas du fichier) :
--   - 30 jours après la fin d'un signalement, le lien entre l'empreinte du
--     téléphone et ce signalement est effacé (auteur, votes, signalements
--     de contenu) ;
--   - le contenu masqué par la modération est effacé après 90 jours ;
--   - le journal de modération et les annonces générales sont gardés un an ;
--   - la trace des alertes envoyées (anti-doublon) est gardée 7 jours ;
--   - la trace des calculs d'itinéraire (trajet favori, empreinte de la
--     session) : 24 heures ;
--   - les témoignages (textes de chaque personne, servant au résumé
--     automatique) et la trace des appels à l'IA : 7 jours (24 heures pour
--     les points route, qui gardent l'empreinte de la session) ;
--   - les sessions anonymes inactives depuis 90 jours sont supprimées ;
--   - le journal de sécurité de Supabase Auth est gardé 30 jours ;
--   - chiffres d'utilisation : le détail par appareil est ramené à des
--     totaux par jour, puis effacé après 35 jours (90 jours sans visite
--     pour le premier/dernier jour d'un appareil).
-- Les signalements eux-mêmes restent, anonymes, pour l'historique (sauf
-- les essais effacés par la modération, onglet « Historique »).
-- ---------------------------------------------------------------------
create or replace function vigie_purger_donnees_appareil()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from report_votes v using reports r
   where v.report_id = r.id and r.expires_at < now() - interval '30 days';
  delete from report_authors a using reports r
   where a.report_id = r.id and r.expires_at < now() - interval '30 days';
  delete from report_flags f using reports r
   where f.report_id = r.id and r.expires_at < now() - interval '30 days';
  delete from report_contenu_masque m
   where m.masque_at < now() - interval '90 days';
  delete from moderation_journal j
   where j.created_at < now() - interval '1 year';
  delete from push_envois p
   where p.sent_at < now() - interval '7 days';
  delete from report_temoignages t
   where t.created_at < now() - interval '7 days';
  delete from vigie_ia_appels i
   where i.created_at < now() - interval '7 days'
      or (i.device_key is not null and i.created_at < now() - interval '24 hours');
  delete from vigie_itineraire_appels c
   where c.created_at < now() - interval '24 hours';
  delete from vigie_signal s
   where s.created_at < now() - interval '1 day';
  delete from vigie_annonce_signal s
   where s.created_at < now() - interval '1 day';
  delete from annonces a
   where a.created_at < now() - interval '1 year';
  delete from vigie_erreurs e
   where e.jour < vigie_jour_local() - 14;

  -- Chiffres d'utilisation : totaux par jour (jours terminés), puis le
  -- détail par appareil est effacé.
  insert into vigie_stats_jour (jour, actifs)
  select a.jour, count(*)::int
  from vigie_activite a
  where a.jour < vigie_jour_local()
  group by a.jour
  on conflict (jour) do update set actifs = excluded.actifs;
  delete from vigie_activite a
   where a.jour < vigie_jour_local() - 35;
  delete from vigie_visiteurs v
   where v.dernier_jour < vigie_jour_local() - 90;
  delete from vigie_appareils_equipe e
   where e.derniere_vue < now() - interval '1 year';

  -- Sessions anonymes sans activité depuis 90 jours : supprimées. Elles ne
  -- portent aucun nom, et leur lien avec les signalements est déjà effacé
  -- 30 jours après la fin de chaque signalement.
  begin
    delete from auth.users u
     where u.is_anonymous
       and coalesce(u.last_sign_in_at, u.created_at) < now() - interval '90 days';
  exception when others then
    raise notice 'Sessions anonymes non purgées : %', sqlerrm;
  end;

  -- Journal de sécurité de Supabase Auth (adresses IP des connexions) :
  -- gardé 30 jours.
  begin
    delete from auth.audit_log_entries l
     where l.created_at < now() - interval '30 days';
  exception when others then
    raise notice 'Journal Auth non purgé : %', sqlerrm;
  end;
end;
$$;

-- ---------------------------------------------------------------------
-- Photos : effacées après 7 jours (réglable)
--   Une photo sert à voir l'état de la route sur le moment : elle n'a pas
--   à rester des mois. Chaque nuit, la fonction Supabase « purge-photos »
--   (supabase/functions/purge-photos) efface les fichiers plus anciens que
--   vigie_photos_jours() jours (masqués par la modération compris), puis
--   retire leurs liens. Pendant un épisode cyclonique, on peut allonger la
--   durée (éditeur SQL) :
--     insert into vigie_config (cle, valeur) values ('photos_jours', '30')
--     on conflict (cle) do update set valeur = excluded.valeur;
--   et revenir à 7 jours ensuite :
--     delete from vigie_config where cle = 'photos_jours';
-- ---------------------------------------------------------------------
create or replace function vigie_photos_jours()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select least(greatest(coalesce(
    (select case when valeur ~ '^[0-9]{1,3}$' then valeur::int end
     from vigie_config where cle = 'photos_jours'),
    7), 1), 90);
$$;

-- Fichiers à effacer (appelée par la fonction purge-photos, clé serveur)
create or replace function photos_a_supprimer(p_limite int default 1000)
returns setof text
language sql
stable
security definer
set search_path = public, storage
as $$
  select o.name
  from storage.objects o
  where o.bucket_id = 'report-photos'
    and o.created_at < now() - make_interval(days => vigie_photos_jours())
  order by o.created_at
  limit least(greatest(coalesce(p_limite, 1000), 1), 1000);
$$;

-- RPC : état de santé (route /api/sante, appelée par un moniteur). Ne
-- renvoie que le nombre de signalements actifs, déjà visible sur la carte.
create or replace function vigie_sante()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'ok', true,
    'actifs', (select count(*) from reports
               where resolved_at is null and expires_at > now() and type::text <> 'sos')
  );
$$;

-- Retire les liens des photos effacées (signalements et contenus masqués)
create or replace function photos_supprimees(p_noms text[])
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_host text;
  v_prefixe text;
  v_urls text[];
  v_nb int := 0;
begin
  select valeur into v_host from vigie_config where cle = 'photo_host';
  if v_host is null or p_noms is null or cardinality(p_noms) = 0 then
    return 0;
  end if;
  v_prefixe := 'https://' || v_host || '/storage/v1/object/public/report-photos/';
  select array_agg(v_prefixe || n) into v_urls from unnest(p_noms) as n;
  update reports set photo_url = null where photo_url = any(v_urls);
  get diagnostics v_nb = row_count;
  update report_contenu_masque set photo_url = null where photo_url = any(v_urls);
  return v_nb;
end;
$$;

-- ---------------------------------------------------------------------
-- Vue agrégée par zone nommée (Sprint 1 — remplacée par statistiques_zone,
-- conservée pour d'éventuelles zones officielles plus tard)
-- ---------------------------------------------------------------------
create or replace view zone_history
with (security_invoker = true) as
select
  z.id as zone_id,
  z.name as zone_name,
  z.risk_label,
  count(r.id) filter (where r.created_at > now() - interval '1 year') as incidents_this_year,
  array_agg(
    extract(month from r.created_at) order by r.created_at
  ) filter (where r.created_at > now() - interval '1 year') as incident_months
from zones z
left join reports r on r.zone_id = z.id
group by z.id, z.name, z.risk_label;

-- ---------------------------------------------------------------------
-- Temps réel SANS contenu : quand un signalement change, la base ajoute
-- une ligne dans vigie_signal avec seulement l'heure et une case de
-- ~11 km (position arrondie à 0,1°). Les téléphones dont la zone touche
-- cette case rechargent la carte par signalements_proches_v3. La table
-- reports, elle, n'est plus lisible ni diffusée directement.
-- ---------------------------------------------------------------------
create table if not exists vigie_signal (
  id bigint generated always as identity primary key,
  cellule_lat real not null,
  cellule_lng real not null,
  created_at timestamptz not null default now()
);
create index if not exists vigie_signal_created_idx on vigie_signal (created_at);

create or replace function vigie_emettre_signal()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into vigie_signal (cellule_lat, cellule_lng)
  values (round(new.lat::numeric, 1)::real, round(new.lng::numeric, 1)::real);
  return null;
end;
$$;

drop trigger if exists trg_vigie_signal on reports;
create trigger trg_vigie_signal
after insert or update of confirmations, infirmations, expires_at, resolved_at,
  photo_url, description, source_officielle, fin_annoncee, resume_ia, lat, lng
on reports
for each row execute function vigie_emettre_signal();

-- ---------------------------------------------------------------------
-- Annonces générales : un message vu par TOUT le monde, dans toute la
-- Calédonie, quelle que soit la zone choisie (bandeau en haut de la carte).
-- Annonce d'une commune (agent avec un périmètre, voir « Périmètres ») :
-- même chose, mais seulement dans son périmètre ; le téléphone trie
-- lui-même avec sa position (rien n'est envoyé), et la notification ne
-- part qu'aux zones d'alerte qui touchent le périmètre. Garde-fous
-- comptés par périmètre.
--   - publiées depuis l'écran /moderation (onglet « Annonces »), avec le
--     code d'un modérateur ; plus tard, un partenaire officiel (mairie,
--     Sécurité civile…) pourra recevoir son propre code ;
--   - niveau : info / vigilance / urgence ; texte de 10 à 280 caractères ;
--     source facultative (« Sécurité civile ») ; durée de 1 à 72 h, puis
--     l'annonce disparaît toute seule (ou plus tôt : « Retirer ») ;
--   - notification facultative (vigilance ou urgence seulement) à TOUS les
--     téléphones abonnés aux alertes, quel que soit leur lieu, une seule
--     fois par annonce ;
--   - garde-fous (un code volé ne doit pas pouvoir inonder tout le monde) :
--     10 annonces par 24 h au plus, dont 3 avec notification ;
--   - qui a publié : noté dans moderation_journal, jamais affiché ;
--   - lecture : annonces_actives() ; la table n'est pas lisible
--     directement. Temps réel SANS contenu par vigie_annonce_signal (comme
--     vigie_signal) : les téléphones rechargent les annonces.
-- Envoi des notifications : /api/annonce (adresse = notif_url avec
-- /api/annonce au bout, ou la clé 'annonce_url' de vigie_config), même
-- secret que les alertes routières.
-- ---------------------------------------------------------------------
create table if not exists annonces (
  id uuid primary key default gen_random_uuid(),
  niveau text not null check (niveau in ('info', 'vigilance', 'urgence')),
  texte text not null check (char_length(texte) between 10 and 280),
  source text check (source is null or char_length(source) <= 60),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  retiree_at timestamptz,
  -- notification demandée / serveur d'envoi prévenu / destinataires remis
  notifier boolean not null default false,
  notifie_at timestamptz,
  envoyee_at timestamptz
);
create index if not exists annonces_created_idx on annonces (created_at desc);
-- Annonce d'une commune (agent avec un périmètre) : vue et notifiée
-- seulement dans ce périmètre. Nul = toute la Calédonie.
alter table annonces add column if not exists perimetre_id text
  references perimetres(id) on update cascade;
-- Annonce d'une commune ou d'une province publiée depuis un espace
-- Organisations (décisions « 1a, 2a, 3a » de Patrice du 09/12/2026) : vue
-- seulement DANS son territoire officiel (table communes_nc, migration 08),
-- notifiée aux abonnés dont la zone d'alerte le touche. zone_lat / zone_lng
-- / zone_rayon_m : cercle qui contient tout le territoire (premier tri du
-- téléphone, et seul tri des anciennes versions de l'appli). Le lien vers
-- l'espace (organization_id) est ajouté par la migration 13.
alter table annonces add column if not exists organization_id uuid;
alter table annonces add column if not exists commune_code text;
alter table annonces add column if not exists province text;
alter table annonces add column if not exists zone_lat double precision;
alter table annonces add column if not exists zone_lng double precision;
alter table annonces add column if not exists zone_rayon_m int;
alter table annonces drop constraint if exists annonces_un_seul_territoire;
alter table annonces add constraint annonces_un_seul_territoire check (
  num_nonnulls(perimetre_id, commune_code, province) <= 1
  and (commune_code is null and province is null
       or zone_lat is not null and zone_lng is not null and zone_rayon_m > 0)
);

create table if not exists vigie_annonce_signal (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now()
);
create index if not exists vigie_annonce_signal_created_idx on vigie_annonce_signal (created_at);

create or replace function vigie_emettre_signal_annonce()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into vigie_annonce_signal default values;
  return null;
end;
$$;

drop trigger if exists trg_vigie_annonce_signal on annonces;
create trigger trg_vigie_annonce_signal
after insert or update of retiree_at, expires_at, texte, niveau, source
on annonces
for each row execute function vigie_emettre_signal_annonce();

-- Texte propre : sans caractères de contrôle (sauf retours à la ligne),
-- pas plus d'une ligne vide de suite (fonction interne).
create or replace function vigie_texte_annonce(p_texte text)
returns text
language sql
immutable
set search_path = public
as $$
  select btrim(
    regexp_replace(
      regexp_replace(
        replace(coalesce(p_texte, ''), E'\r', ''),
        E'[\\x01-\\x09\\x0b-\\x1f\\x7f]+', ' ', 'g'),
      E'\\n{3,}', E'\n\n', 'g'),
    E' \n\t');
$$;

-- Zone d'une annonce telle que l'appli la lit : nulle = toute la
-- Calédonie ; périmètre (cercle) d'un agent de /pro ; ou territoire d'un
-- espace Organisations : cercle englobant + « territoire » (le téléphone
-- vérifie ensuite avec le contour de la commune, public/communes-nc.json).
create or replace function vigie_annonce_zone(
  p_perimetre text, p_commune text, p_province text, p_source text,
  p_lat double precision, p_lng double precision, p_rayon_m int
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case
    when p_perimetre is not null then vigie_perimetre_json(p_perimetre)
    when p_commune is not null or p_province is not null then jsonb_build_object(
      'id', coalesce(p_commune, p_province),
      'nom', coalesce(p_source, ''),
      'lat', p_lat,
      'lng', p_lng,
      'rayon_m', p_rayon_m,
      'territoire', jsonb_build_object(
        'genre', case when p_commune is not null then 'commune' else 'province' end,
        'code', coalesce(p_commune, p_province)))
  end;
$$;

-- Une zone d'alerte (lieu + rayon) touche-t-elle la zone de l'annonce ?
-- Toute la Calédonie : oui ; périmètre de /pro : cercle ; territoire d'un
-- espace : limites officielles (communes_nc n'est lue que pour celles-là).
create or replace function vigie_zone_touche_annonce(
  p_perimetre text, p_commune text, p_province text,
  p_lat double precision, p_lng double precision, p_rayon_m int
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
begin
  if p_commune is null and p_province is null then
    return vigie_zone_touche_perimetre(p_perimetre, p_lat, p_lng, p_rayon_m);
  end if;
  if p_lat is null or p_lng is null then
    return false;
  end if;
  return exists (
    select 1 from communes_nc c
    where (c.code = p_commune or c.province = p_province)
      and st_dwithin(c.geom::geography, st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography,
                     greatest(coalesce(p_rayon_m, 0), 0))
  );
end;
$$;

-- RPC : annonces en cours (tout le monde, sans session). Les plus graves
-- d'abord, puis les plus récentes. Jamais qui les a publiées.
-- « zone » : nulle = toute la Calédonie ; sinon le périmètre de la
-- commune (centre + rayon) ou le territoire d'un espace, et le téléphone
-- ne la montre que s'il est dedans. 5 annonces pour toute la Calédonie au
-- plus, 60 des communes et provinces.
create or replace function annonces_actives()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id,
      'niveau', a.niveau,
      'texte', a.texte,
      'source', a.source,
      'created_at', a.created_at,
      'expires_at', a.expires_at,
      'zone', vigie_annonce_zone(a.perimetre_id, a.commune_code, a.province, a.source, a.zone_lat, a.zone_lng, a.zone_rayon_m)
    ) order by case a.niveau when 'urgence' then 0 when 'vigilance' then 1 else 2 end, a.created_at desc),
    '[]'::jsonb)
  from (
    (select * from annonces
     where retiree_at is null and expires_at > now()
       and perimetre_id is null and commune_code is null and province is null
     order by created_at desc
     limit 5)
    union all
    (select * from annonces
     where retiree_at is null and expires_at > now()
       and (perimetre_id is not null or commune_code is not null or province is not null)
     order by created_at desc
     limit 60)
  ) a;
$$;

-- RPC (modération) : publier une annonce pour toute la Calédonie, ou pour
-- le périmètre de l'agent d'une commune (choisi par la base, jamais par
-- l'appli)
create or replace function moderation_annonce_publier(
  p_code text,
  p_niveau text,
  p_texte text,
  p_source text default null,
  p_duree_h int default 6,
  p_notifier boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
  v_texte text := vigie_texte_annonce(p_texte);
  v_source text := left(nullif(btrim(regexp_replace(coalesce(p_source, ''), E'[\\x01-\\x1f\\x7f]+', ' ', 'g')), ''), 60);
  v_notifier boolean := coalesce(p_notifier, false);
  v_id uuid;
  v_url text;
  v_secret text;
  v_perimetre text;
begin
  v_nom := vigie_moderateur(p_code);
  v_perimetre := vigie_perimetre_moderateur(v_nom);

  if p_niveau is null or p_niveau not in ('info', 'vigilance', 'urgence') then
    raise exception 'annonce_niveau_invalide';
  end if;
  if char_length(v_texte) < 10 then
    raise exception 'annonce_trop_courte';
  end if;
  if char_length(v_texte) > 280 then
    raise exception 'annonce_trop_longue';
  end if;
  if p_duree_h is null or p_duree_h < 1 or p_duree_h > 72 then
    raise exception 'annonce_duree_invalide';
  end if;
  if v_notifier and p_niveau = 'info' then
    raise exception 'annonce_notif_info';
  end if;

  -- Garde-fous comptés par périmètre (toute la Calédonie = nul ; les
  -- annonces des espaces Organisations ont leurs propres limites)
  if (select count(*) from annonces
      where created_at > now() - interval '24 hours'
        and perimetre_id is not distinct from v_perimetre
        and commune_code is null and province is null) >= 10 then
    raise exception 'trop_d_annonces';
  end if;
  if v_notifier
     and (select count(*) from annonces
          where notifier and created_at > now() - interval '24 hours'
            and perimetre_id is not distinct from v_perimetre
            and commune_code is null and province is null) >= 3 then
    raise exception 'trop_de_notifications';
  end if;

  insert into annonces (niveau, texte, source, expires_at, notifier, perimetre_id)
  values (p_niveau, v_texte, v_source, now() + make_interval(hours => p_duree_h), v_notifier, v_perimetre)
  returning id into v_id;

  insert into moderation_journal (moderateur, report_id, action, detail)
  values (v_nom, null, 'annonce_publier', v_id::text);

  -- Notification à tous les abonnés : le serveur d'envoi est prévenu. Sans
  -- configuration ou sans pg_net, l'annonce est quand même publiée.
  if v_notifier then
    select valeur into v_url from vigie_config where cle = 'annonce_url';
    if v_url is null then
      select regexp_replace(valeur, '/api/notifier/?$', '/api/annonce')
      into v_url from vigie_config where cle = 'notif_url';
      if v_url !~ '/api/annonce$' then
        v_url := null;
      end if;
    end if;
    select valeur into v_secret from vigie_config where cle = 'notif_secret';
    if v_url is not null and v_secret is not null then
      begin
        perform net.http_post(
          url := v_url,
          body := jsonb_build_object('annonce_id', v_id),
          headers := jsonb_build_object('Content-Type', 'application/json', 'x-vigie-secret', v_secret),
          timeout_milliseconds := 60000
        );
        update annonces set notifie_at = now() where id = v_id;
      exception when others then
        -- pg_net absent ou en panne : annonce visible, sans notification.
        null;
      end;
    end if;
  end if;

  return jsonb_build_object(
    'ok', true,
    'id', v_id,
    'notifiee', exists (select 1 from annonces where id = v_id and notifie_at is not null),
    'zone', vigie_perimetre_json(v_perimetre)
  );
end;
$$;

-- RPC (modération) : retirer une annonce avant l'heure prévue
create or replace function moderation_annonce_retirer(p_code text, p_annonce_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
  v_perimetre text;
begin
  v_nom := vigie_moderateur(p_code);
  v_perimetre := vigie_perimetre_moderateur(v_nom);
  -- Agent d'une commune : seulement les annonces de son périmètre.
  update annonces
  set retiree_at = coalesce(retiree_at, now())
  where id = p_annonce_id
    and (v_perimetre is null or perimetre_id = v_perimetre);
  if not found then
    raise exception 'annonce_introuvable';
  end if;
  insert into moderation_journal (moderateur, report_id, action, detail)
  values (v_nom, null, 'annonce_retirer', p_annonce_id::text);
  return jsonb_build_object('ok', true);
end;
$$;

-- RPC (modération) : annonces des 7 derniers jours (et en cours), qui les
-- a publiées, et nombre de téléphones abonnés aux alertes. Agent d'une
-- commune : seulement son périmètre, et les abonnés qui le touchent.
create or replace function moderation_annonces(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_liste jsonb;
  v_perimetre text;
begin
  v_perimetre := vigie_perimetre_moderateur(vigie_moderateur(p_code));

  select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id,
      'niveau', a.niveau,
      'texte', a.texte,
      'source', a.source,
      'created_at', a.created_at,
      'expires_at', a.expires_at,
      'retiree_at', a.retiree_at,
      'actif', (a.retiree_at is null and a.expires_at > now()),
      'notifier', a.notifier,
      'envoyee', (a.envoyee_at is not null),
      'auteur', (select j.moderateur from moderation_journal j
                 where j.action = 'annonce_publier' and j.detail = a.id::text
                 order by j.created_at limit 1),
      'zone', vigie_annonce_zone(a.perimetre_id, a.commune_code, a.province, a.source, a.zone_lat, a.zone_lng, a.zone_rayon_m)
    ) order by a.created_at desc), '[]'::jsonb)
  into v_liste
  from (
    select * from annonces
    where (created_at > now() - interval '7 days'
           or (retiree_at is null and expires_at > now()))
      and (v_perimetre is null or perimetre_id = v_perimetre)
    order by created_at desc
    limit 50
  ) a;

  return jsonb_build_object(
    'annonces', v_liste,
    'perimetre', vigie_perimetre_json(v_perimetre),
    'abonnes', (select count(*) from push_abonnements p
                where vigie_zone_touche_perimetre(v_perimetre, p.lat, p.lng, p.rayon_km * 1000)),
    'notifiees_24h', (select count(*) from annonces
                      where notifier and created_at > now() - interval '24 hours'
                        and perimetre_id is not distinct from v_perimetre
                        and commune_code is null and province is null),
    'publiees_24h', (select count(*) from annonces
                     where created_at > now() - interval '24 hours'
                       and perimetre_id is not distinct from v_perimetre
                       and commune_code is null and province is null)
  );
end;
$$;

-- RPC (serveur d'envoi) : l'annonce et TOUS les téléphones abonnés aux
-- alertes, quel que soit leur lieu (annonce d'une commune : ceux dont la
-- zone d'alerte touche son périmètre, ou son territoire officiel pour un
-- espace Organisations). Remis une seule fois par annonce.
create or replace function annonce_destinataires(p_secret text, p_annonce_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_a annonces%rowtype;
  v_premiere boolean;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;

  update annonces
  set envoyee_at = now()
  where id = p_annonce_id and notifier and envoyee_at is null
  returning true into v_premiere;

  select * into v_a from annonces where id = p_annonce_id;
  if not found then
    raise exception 'annonce_introuvable';
  end if;

  return jsonb_build_object(
    'annonce', jsonb_build_object(
      'id', v_a.id,
      'niveau', v_a.niveau,
      'texte', v_a.texte,
      'source', v_a.source,
      'expires_at', v_a.expires_at,
      'actif', (v_a.retiree_at is null and v_a.expires_at > now()),
      'zone', vigie_annonce_zone(v_a.perimetre_id, v_a.commune_code, v_a.province, v_a.source,
                                 v_a.zone_lat, v_a.zone_lng, v_a.zone_rayon_m)
    ),
    'abonnements', case when coalesce(v_premiere, false) then coalesce(
      (select jsonb_agg(jsonb_build_object('endpoint', p.endpoint, 'p256dh', p.p256dh, 'auth', p.auth))
       from push_abonnements p
       where vigie_zone_touche_annonce(v_a.perimetre_id, v_a.commune_code, v_a.province,
                                       p.lat, p.lng, p.rayon_km * 1000)),
      '[]'::jsonb) else '[]'::jsonb end
  );
end;
$$;

-- ---------------------------------------------------------------------
-- Résumé automatique (IA) des témoignages
--   - quand 2 personnes au moins ont décrit le même événement (doublons
--     fusionnés), la base prévient le serveur (/api/resumer, par pg_net,
--     même secret que les alertes). Le serveur lit les témoignages
--     (ia_temoignages), les fait résumer en une ou deux phrases par l'IA
--     Claude (Anthropic), puis enregistre le résumé (ia_enregistrer_resume) ;
--   - envoyé à l'IA : le type, le nom du lieu, l'âge du signalement et les
--     textes. Jamais qui les a écrits, ni photo, ni position ;
--   - le résumé est public (fiche du signalement, « résumé automatique ») et
--     masqué avec la photo et le texte par la modération ;
--   - garde-fous de coût : une demande à la fois par signalement, rien si
--     aucun témoignage nouveau, et au plus vigie_ia_max_heure() appels par
--     heure pour toute la base (60 par défaut, clé 'ia_max_heure') ;
--   - couper l'IA (éditeur SQL) :
--       insert into vigie_config (cle, valeur) values ('ia_resume', 'non')
--       on conflict (cle) do update set valeur = excluded.valeur;
--     la rallumer : delete from vigie_config where cle = 'ia_resume';
-- Adresse : notif_url avec /api/resumer au bout, ou la clé 'ia_url'.
-- Côté Vercel : variable ANTHROPIC_API_KEY (sans elle, aucun résumé).
-- ---------------------------------------------------------------------
create table if not exists vigie_ia_appels (
  id bigint generated always as identity primary key,
  report_id uuid,  -- nul pour un essai depuis /moderation ou un point route
  origine text not null default 'resume',
  created_at timestamptz not null default now()
);
create index if not exists vigie_ia_appels_created_idx on vigie_ia_appels (created_at);
-- Point route (mode conduite) : empreinte de la session, pour limiter les
-- abus (1 par minute, 40 par jour). Effacé après 24 heures par la purge.
alter table vigie_ia_appels add column if not exists device_key text;
alter table vigie_ia_appels drop constraint if exists vigie_ia_appels_origine_check;
alter table vigie_ia_appels add constraint vigie_ia_appels_origine_check
  check (origine in ('resume', 'essai', 'point_route', 'photo'));
create index if not exists vigie_ia_appels_session_idx
  on vigie_ia_appels (device_key, created_at) where device_key is not null;

create or replace function vigie_ia_active()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select valeur from vigie_config where cle = 'ia_resume'), 'oui') <> 'non';
$$;

create or replace function vigie_ia_max_heure()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select least(greatest(coalesce(
    (select case when valeur ~ '^[0-9]{1,4}$' then valeur::int end
     from vigie_config where cle = 'ia_max_heure'),
    60), 1), 1000);
$$;

-- Résumés et essais (les points route ont leur propre limite, plus bas).
create or replace function vigie_ia_quota_ok()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select (select count(*) from vigie_ia_appels
          where origine in ('resume', 'essai') and created_at > now() - interval '1 hour')
         < vigie_ia_max_heure();
$$;

-- Demande un résumé au serveur si c'est utile (fonction interne, appelée
-- par creer_signalement_v3 et vigie_retablir_contenu). Sans configuration
-- ou sans pg_net, elle ne fait rien et ne bloque jamais le signalement.
create or replace function vigie_demander_resume(p_report_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_r reports%rowtype;
  v_url text;
  v_secret text;
begin
  if not vigie_ia_active() then
    return false;
  end if;
  select * into v_r from reports where id = p_report_id;
  if not found
     or v_r.type::text = 'sos'
     or v_r.resolved_at is not null
     or v_r.expires_at <= now()
     or v_r.contenu_masque_at is not null then
    return false;
  end if;
  -- Un seul témoignage : sa description suffit.
  if (select count(*) from report_temoignages where report_id = p_report_id) < 2 then
    return false;
  end if;
  -- Rien de nouveau depuis le dernier résumé.
  if not exists (
    select 1 from report_temoignages
    where report_id = p_report_id
      and created_at > coalesce(v_r.resume_ia_version, '-infinity'::timestamptz)
  ) then
    return false;
  end if;
  -- Une demande déjà en cours (moins d'une minute) : avant de finir, le
  -- serveur vérifie s'il est arrivé d'autres témoignages et les reprend.
  if v_r.resume_ia_demande_at > now() - interval '1 minute' then
    return false;
  end if;
  if not vigie_ia_quota_ok() then
    return false;
  end if;

  select valeur into v_url from vigie_config where cle = 'ia_url';
  if v_url is null then
    select regexp_replace(valeur, '/api/notifier/?$', '/api/resumer')
    into v_url from vigie_config where cle = 'notif_url';
    if v_url !~ '/api/resumer$' then
      v_url := null;
    end if;
  end if;
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_url is null or v_secret is null then
    return false;
  end if;

  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('report_id', p_report_id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-vigie-secret', v_secret),
      timeout_milliseconds := 30000
    );
  exception when others then
    -- pg_net absent ou en panne : pas de résumé cette fois, rien ne bloque.
    return false;
  end;

  update reports set resume_ia_demande_at = now() where id = p_report_id;
  insert into vigie_ia_appels (report_id, origine) values (p_report_id, 'resume');
  return true;
end;
$$;

-- RPC (serveur) : ce qu'il faut pour écrire le résumé. Les 12 témoignages
-- les plus récents, avec leur âge en minutes ; jamais qui les a écrits.
-- « version » = heure du dernier témoignage, à renvoyer telle quelle à
-- ia_enregistrer_resume.
create or replace function ia_temoignages(p_secret text, p_report_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_r reports%rowtype;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  select * into v_r from reports where id = p_report_id;
  if not found then
    raise exception 'signalement_introuvable';
  end if;

  return jsonb_build_object(
    'report', jsonb_build_object(
      'id', v_r.id,
      'type', v_r.type,
      'lieu', v_r.lieu,
      'minutes', floor(extract(epoch from now() - v_r.created_at) / 60)::int,
      'source_officielle', v_r.source_officielle,
      'confirmations', v_r.confirmations,
      'infirmations', v_r.infirmations,
      'actif', (v_r.resolved_at is null and v_r.expires_at > now()),
      'masque', (v_r.contenu_masque_at is not null)
    ),
    'nb', (select count(*) from report_temoignages where report_id = p_report_id),
    'version', (select max(created_at) from report_temoignages where report_id = p_report_id),
    'temoignages', coalesce((
      select jsonb_agg(jsonb_build_object(
               'texte', t.texte,
               'minutes', floor(extract(epoch from now() - t.created_at) / 60)::int
             ) order by t.created_at)
      from (
        select texte, created_at from report_temoignages
        where report_id = p_report_id
        order by created_at desc
        limit 12
      ) t), '[]'::jsonb)
  );
end;
$$;

-- RPC (serveur) : enregistre le résumé. p_resume nul = l'IA n'a rien
-- trouvé d'utile (on garde l'ancien résumé, sans redemander pour ces
-- textes). Un résumé plus ancien (version dépassée) n'écrase jamais un
-- plus récent. Retour : « nouveaux » = d'autres témoignages sont arrivés
-- entre-temps (le serveur refait un passage).
create or replace function ia_enregistrer_resume(
  p_secret text,
  p_report_id uuid,
  p_resume text,
  p_nb int,
  p_version timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  -- une seule ligne, espaces et caractères de contrôle ramenés à un espace
  v_resume text := left(nullif(btrim(regexp_replace(coalesce(p_resume, ''), E'[\\s\\x01-\\x1f\\x7f]+', ' ', 'g')), ''), 240);
  v_nb int;
  v_enregistre boolean := false;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  if p_version is null then
    raise exception 'version_manquante';
  end if;
  if char_length(v_resume) < 10 then
    v_resume := null;
  end if;

  select count(*) into v_nb from report_temoignages where report_id = p_report_id;

  update reports
  set resume_ia = coalesce(v_resume, resume_ia),
      resume_ia_nb = case when v_resume is not null
                          then least(greatest(coalesce(p_nb, v_nb), 2), v_nb)
                          else resume_ia_nb end,
      resume_ia_version = p_version,
      resume_ia_demande_at = null
  where id = p_report_id
    and contenu_masque_at is null
    and (resume_ia_version is null or p_version > resume_ia_version);
  v_enregistre := found;

  -- Dans tous les cas, la demande en cours est terminée.
  update reports set resume_ia_demande_at = null
  where id = p_report_id and resume_ia_demande_at is not null;

  return jsonb_build_object(
    'ok', true,
    'enregistre', v_enregistre and v_resume is not null,
    'nouveaux', exists (
      select 1 from reports r
      where r.id = p_report_id
        and r.contenu_masque_at is null
        and r.resolved_at is null
        and r.expires_at > now()
        and exists (select 1 from report_temoignages t
                    where t.report_id = r.id and t.created_at > p_version)
    )
  );
end;
$$;

-- RPC (modération) : autorise un essai de l'IA depuis /moderation (onglet
-- « IA ») avec des témoignages inventés. Rien n'est enregistré, mais
-- l'essai compte dans la limite par heure.
create or replace function moderation_ia_essai(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_nom text;
begin
  v_nom := vigie_moderateur_equipe(p_code);
  if not vigie_ia_active() then
    raise exception 'ia_coupee';
  end if;
  if not vigie_ia_quota_ok() then
    raise exception 'ia_quota';
  end if;
  insert into vigie_ia_appels (report_id, origine) values (null, 'essai');
  return jsonb_build_object(
    'ok', true,
    'nom', v_nom,
    'appels_heure', (select count(*) from vigie_ia_appels
                     where origine in ('resume', 'essai') and created_at > now() - interval '1 hour'),
    'max_heure', vigie_ia_max_heure()
  );
end;
$$;

-- ---------------------------------------------------------------------
-- Point route (mode conduite) : au démarrage et à la demande, l'IA dit ce
-- qui est signalé sur les 10 km devant le conducteur.
--   - le téléphone choisit lui-même les événements devant lui (sa position
--     ne part pas) et envoie leurs identifiants et leurs distances à
--     /api/point-route, avec sa session anonyme ;
--   - ia_point_route_preparer vérifie la session et les limites, puis
--     renvoie le contenu PUBLIC de ces signalements (celui de la carte) :
--     l'IA ne peut parler que de vrais signalements en cours ;
--   - limites : 1 point route par minute et 40 par jour par session ;
--     vigie_ia_point_route_max_heure() pour toute la base (300 par heure par
--     défaut, clé 'ia_point_route_max_heure') ; interrupteur 'ia_resume'
--     commun avec le résumé ;
--   - la trace (empreinte de session + heure) est effacée après 24 heures.
-- ---------------------------------------------------------------------
create or replace function vigie_ia_point_route_max_heure()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select least(greatest(coalesce(
    (select case when valeur ~ '^[0-9]{1,5}$' then valeur::int end
     from vigie_config where cle = 'ia_point_route_max_heure'),
    300), 1), 10000);
$$;

create or replace function ia_point_route_preparer(p_ids uuid[])
returns jsonb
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
  if not vigie_ia_active() then
    raise exception 'ia_coupee';
  end if;
  if p_ids is null or cardinality(p_ids) = 0 or cardinality(p_ids) > 10 then
    raise exception 'point_route_invalide';
  end if;
  if exists (
    select 1 from vigie_ia_appels
    where origine = 'point_route' and device_key = v_key and created_at > now() - interval '1 minute'
  ) then
    raise exception 'point_route_trop_tot';
  end if;
  if (
    select count(*) from vigie_ia_appels
    where origine = 'point_route' and device_key = v_key and created_at > now() - interval '24 hours'
  ) >= 40 then
    raise exception 'point_route_jour';
  end if;
  if (
    select count(*) from vigie_ia_appels
    where origine = 'point_route' and created_at > now() - interval '1 hour'
  ) >= vigie_ia_point_route_max_heure() then
    raise exception 'ia_quota';
  end if;

  insert into vigie_ia_appels (report_id, origine, device_key) values (null, 'point_route', v_key);

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id,
      'type', r.type,
      'lieu', r.lieu,
      'minutes', floor(extract(epoch from now() - r.created_at) / 60)::int,
      'confirmations', r.confirmations,
      'infirmations', r.infirmations,
      'source_officielle', r.source_officielle,
      'relais_source', r.relais_source,
      'description', case when r.contenu_masque_at is null then r.description end,
      'resume_ia', case when r.contenu_masque_at is null then r.resume_ia end,
      'fin_annoncee', r.fin_annoncee
    ))
    from reports r
    where r.id = any(p_ids)
      and r.type::text <> 'sos'
      and r.resolved_at is null
      and r.expires_at > now()
  ), '[]'::jsonb);
end;
$$;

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

-- ---------------------------------------------------------------------
-- Erreurs des téléphones (anonymes)
--   Quand l'appli plante sur un téléphone, elle envoie le message
--   d'erreur, l'écran et le navigateur (lib/erreurs.ts) : jamais de
--   position, de nom ni d'identifiant de session. Les nombres longs
--   (coordonnées, numéros), les adresses e-mail et la fin des liens
--   (?…) sont effacés ici aussi. Les mêmes erreurs sont regroupées par
--   jour (compteur), 300 erreurs différentes par jour au plus (les
--   suivantes sont ignorées), effacées après 14 jours. Lecture avec un
--   code de modérateur (onglet « Chiffres » de /moderation).
-- ---------------------------------------------------------------------
create table if not exists vigie_erreurs (
  jour date not null,
  empreinte text not null,
  message text not null,
  ecran text,
  navigateur text,
  nombre int not null default 1,
  premiere timestamptz not null default now(),
  derniere timestamptz not null default now(),
  primary key (jour, empreinte)
);

create or replace function vigie_texte_erreur(p_texte text, p_max int)
returns text
language sql
immutable
set search_path = pg_catalog
as $$
  select nullif(left(btrim(
    regexp_replace(
      regexp_replace(
        regexp_replace(
          regexp_replace(
            regexp_replace(coalesce(p_texte, ''), E'[\\x01-\\x1f\\x7f]+', ' ', 'g'),
            '\?[^\s"'')]*', '', 'g'),
          '[^\s@"''<>]+@[^\s@"''<>]+', '<courriel>', 'g'),
        '-?\d{1,3}\.\d{3,}', '<nombre>', 'g'),
      '\d{6,}', '<nombre>', 'g')
  ), p_max), '')
$$;

create or replace function vigie_erreur_signaler(
  p_message text,
  p_ecran text default null,
  p_navigateur text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_jour date := vigie_jour_local();
  v_message text := vigie_texte_erreur(p_message, 300);
  v_ecran text := vigie_texte_erreur(p_ecran, 80);
  v_nav text := vigie_texte_erreur(p_navigateur, 60);
  v_empreinte text;
begin
  if v_message is null then
    return;
  end if;
  -- Erreurs du navigateur, pas de l'appli (Firefox sur iPhone, portefeuille
  -- crypto, scripts ajoutés par l'utilisateur) : vues le 05/11/2026 sur
  -- iPhone. Aussi filtrées sur le téléphone (IGNOREES de
  -- lib/erreurs-texte.ts) : garder les deux listes alignées.
  if v_message ~* '(__firefox__|window\.ethereum|user-script:)' then
    return;
  end if;
  v_empreinte := md5(v_message || '|' || coalesce(v_ecran, ''));
  update vigie_erreurs
     set nombre = least(nombre + 1, 1000000), derniere = now()
   where jour = v_jour and empreinte = v_empreinte;
  if found then
    return;
  end if;
  -- Trop d'erreurs différentes aujourd'hui : les suivantes sont ignorées
  -- (la table ne peut pas grossir sans limite).
  if (select count(*) from vigie_erreurs where jour = v_jour) >= 300 then
    return;
  end if;
  insert into vigie_erreurs (jour, empreinte, message, ecran, navigateur)
  values (v_jour, v_empreinte, v_message, v_ecran, v_nav)
  on conflict (jour, empreinte) do update
    set nombre = least(vigie_erreurs.nombre + 1, 1000000), derniere = now();
end;
$$;

-- RPC : les erreurs des 14 derniers jours (50 au plus, les plus récentes)
create or replace function moderation_erreurs(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform vigie_moderateur_equipe(p_code);
  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'message', e.message,
        'ecran', e.ecran,
        'navigateur', e.navigateur,
        'nombre', e.nombre,
        'jours', e.jours,
        'derniere', e.derniere
      )
      order by e.derniere desc
    )
    from (
      select message, ecran, max(navigateur) as navigateur, sum(nombre)::int as nombre,
             count(*)::int as jours, max(derniere) as derniere
      from vigie_erreurs
      where jour > vigie_jour_local() - 14
      group by message, ecran
      order by max(derniere) desc
      limit 50
    ) e
  ), '[]'::jsonb);
end;
$$;

-- ---------------------------------------------------------------------
-- Droits d'accès
--   - les signalements ne se lisent QUE par les fonctions (RPC) : elles
--     ne montrent que ce qui doit l'être (signalements actifs, jamais de
--     SOS, jamais qui les a envoyés) ; la table reports n'est pas lisible
--     directement ;
--   - aucune écriture directe depuis l'appli : tout passe par les RPC ;
--   - auteurs et votes illisibles depuis l'appli.
-- ---------------------------------------------------------------------
alter table zones enable row level security;
alter table reports enable row level security;
alter table vigie_signal enable row level security;
alter table report_authors enable row level security;
alter table report_votes enable row level security;
alter table report_flags enable row level security;
alter table report_contenu_masque enable row level security;
alter table moderateurs enable row level security;
alter table moderation_journal enable row level security;
alter table vigie_config enable row level security;
alter table push_abonnements enable row level security;
alter table push_envois enable row level security;
alter table moderation_alertes enable row level security;
alter table vigie_activite enable row level security;
alter table vigie_visiteurs enable row level security;
alter table vigie_sources_jour enable row level security;
alter table vigie_stats_jour enable row level security;
alter table vigie_appareils_equipe enable row level security;
alter table annonces enable row level security;
alter table vigie_annonce_signal enable row level security;
alter table report_temoignages enable row level security;
alter table vigie_ia_appels enable row level security;
alter table vigie_erreurs enable row level security;
alter table push_trajets enable row level security;
alter table vigie_itineraire_appels enable row level security;
alter table perimetres enable row level security;

drop policy if exists "zones lecture publique" on zones;
create policy "zones lecture publique" on zones for select using (true);

drop policy if exists "reports lecture publique" on reports;
drop policy if exists "reports insertion anonyme" on reports;

drop policy if exists "signal lecture publique" on vigie_signal;
create policy "signal lecture publique" on vigie_signal for select using (true);

drop policy if exists "signal annonce lecture publique" on vigie_annonce_signal;
create policy "signal annonce lecture publique" on vigie_annonce_signal for select using (true);

grant usage on schema public to anon, authenticated;
grant select on zones to anon, authenticated;
grant select on vigie_signal to anon, authenticated;
grant select on vigie_annonce_signal to anon, authenticated;
revoke all on reports from anon, authenticated;
revoke all on zone_history from anon, authenticated;
-- Lecture seule pour l'appli : ni écriture, ni vidage (TRUNCATE), ni
-- déclencheur, ni clé étrangère (revue de sécurité du 11/11/2026).
revoke insert, update, delete, truncate, references, trigger on vigie_signal from anon, authenticated;
revoke insert, update, delete, truncate, references, trigger on zones from anon, authenticated;
revoke all on report_authors from anon, authenticated;
revoke all on report_votes from anon, authenticated;
revoke all on report_flags from anon, authenticated;
revoke all on report_contenu_masque from anon, authenticated;
revoke all on moderateurs from anon, authenticated;
revoke all on moderation_journal from anon, authenticated;
revoke all on vigie_config from anon, authenticated;
revoke all on push_abonnements from anon, authenticated;
revoke all on push_envois from anon, authenticated;
revoke all on moderation_alertes from anon, authenticated;
revoke all on vigie_activite from anon, authenticated;
revoke all on vigie_visiteurs from anon, authenticated;
revoke all on vigie_sources_jour from anon, authenticated;
revoke all on vigie_stats_jour from anon, authenticated;
revoke all on vigie_appareils_equipe from anon, authenticated;
revoke all on annonces from anon, authenticated;
revoke insert, update, delete, truncate, references, trigger on vigie_annonce_signal from anon, authenticated;
revoke all on report_temoignages from anon, authenticated;
revoke all on vigie_ia_appels from anon, authenticated;
revoke all on vigie_erreurs from anon, authenticated;
revoke all on push_trajets from anon, authenticated;
revoke all on vigie_itineraire_appels from anon, authenticated;
revoke all on perimetres from anon, authenticated;

revoke execute on function vigie_appliquer_vote(uuid, text, text) from public, anon, authenticated;
revoke execute on function vigie_masquer_contenu(uuid, text) from public, anon, authenticated;
revoke execute on function vigie_retablir_contenu(uuid) from public, anon, authenticated;
revoke execute on function vigie_purger_donnees_appareil() from public, anon, authenticated;
revoke execute on function vigie_noter_appareil_equipe() from public, anon, authenticated;
revoke execute on function vigie_code_moderation(text) from public, anon, authenticated;
revoke execute on function vigie_ajouter_moderateur(text, text) from public, anon, authenticated;
revoke execute on function vigie_retirer_moderateur(text) from public, anon, authenticated;
revoke execute on function vigie_moderateur(text) from public, anon, authenticated;
-- Périmètres des communes : fonctions internes ou de l'éditeur SQL.
revoke execute on function vigie_moderateur_equipe(text) from public, anon, authenticated;
revoke execute on function vigie_perimetre_moderateur(text) from public, anon, authenticated;
revoke execute on function vigie_perimetre_json(text) from public, anon, authenticated;
revoke execute on function vigie_dans_perimetre(text, double precision, double precision) from public, anon, authenticated;
revoke execute on function vigie_zone_touche_perimetre(text, double precision, double precision, int) from public, anon, authenticated;
revoke execute on function vigie_ajouter_perimetre(text, text, double precision, double precision, numeric) from public, anon, authenticated;
revoke execute on function vigie_limiter_moderateur(text, text) from public, anon, authenticated;
revoke execute on function vigie_ajouter_agent(text, text, text) from public, anon, authenticated;
revoke execute on function vigie_envoyer_alarme(text, text) from public, anon, authenticated;
revoke execute on function vigie_nom_perimetre(text) from public, anon, authenticated;
revoke execute on function vigie_alarme_perimetres() from public, anon, authenticated;
revoke execute on function vigie_secret_notif_ok(text) from public, anon, authenticated;
revoke execute on function vigie_signal_notification() from public, anon, authenticated;
revoke execute on function vigie_alarme_moderateurs() from public, anon, authenticated;
revoke execute on function vigie_photo_url_valide(text) from public, anon, authenticated;
revoke execute on function vigie_cle_session() from public, anon, authenticated;
revoke execute on function vigie_emettre_signal() from public, anon, authenticated;
revoke execute on function vigie_emettre_signal_annonce() from public, anon, authenticated;
revoke execute on function vigie_texte_annonce(text) from public, anon, authenticated;
revoke execute on function vigie_annonce_zone(text, text, text, text, double precision, double precision, int) from public, anon, authenticated;
revoke execute on function vigie_zone_touche_annonce(text, text, text, double precision, double precision, int) from public, anon, authenticated;
revoke execute on function vigie_photos_jours() from public, anon, authenticated;
revoke execute on function photos_a_supprimer(int) from public, anon, authenticated;
revoke execute on function photos_supprimees(text[]) from public, anon, authenticated;
grant execute on function photos_a_supprimer(int) to service_role;
grant execute on function photos_supprimees(text[]) to service_role;
revoke execute on function vigie_limite_signalements(text) from public, anon, authenticated;
revoke execute on function vigie_photos_recentes() from public, anon;
grant execute on function vigie_photos_recentes() to authenticated;

grant execute on function statistiques_zone(double precision, double precision, integer) to anon, authenticated;
grant execute on function vigie_sante() to anon, authenticated;
-- Lectures : ouvertes à tous (la carte est publique).
grant execute on function signalements_proches_v3(double precision, double precision, integer) to anon, authenticated;
grant execute on function signalement_detail_v3(uuid) to anon, authenticated;
-- Écritures : seulement avec une session (anonyme) Supabase.
revoke execute on function creer_signalement_v3(report_type, double precision, double precision, text, text, text, text) from public, anon;
revoke execute on function voter_signalement_v3(uuid, text, double precision, double precision) from public, anon;
revoke execute on function relayer_signalement_v3(report_type, double precision, double precision, text, text) from public, anon;
revoke execute on function signaler_contenu_v3(uuid, text) from public, anon;
grant execute on function creer_signalement_v3(report_type, double precision, double precision, text, text, text, text) to authenticated;
grant execute on function voter_signalement_v3(uuid, text, double precision, double precision) to authenticated;
grant execute on function relayer_signalement_v3(report_type, double precision, double precision, text, text) to authenticated;
grant execute on function signaler_contenu_v3(uuid, text) to authenticated;
revoke execute on function moderation_verifier(text) from public, anon;
grant execute on function moderation_verifier(text) to authenticated;
revoke execute on function moderation_liste(text, text) from public, anon;
grant execute on function moderation_liste(text, text) to authenticated;
revoke execute on function moderation_action(text, uuid, text, text) from public, anon;
grant execute on function moderation_action(text, uuid, text, text) to authenticated;
revoke execute on function moderation_chantier(text, uuid, text, date) from public, anon;
grant execute on function moderation_chantier(text, uuid, text, date) to authenticated;
-- Vigie NC Pro : publier, lister et prolonger les points officiels (code
-- du modérateur obligatoire).
revoke execute on function vigie_pro_publications_max_jour() from public, anon, authenticated;
revoke execute on function moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text) from public, anon;
grant execute on function moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text) to authenticated;
revoke execute on function moderation_publications(text) from public, anon;
grant execute on function moderation_publications(text) to authenticated;
revoke execute on function moderation_prolonger(text, uuid, int) from public, anon;
grant execute on function moderation_prolonger(text, uuid, int) to authenticated;
grant execute on function notif_abonner(text, text, text, double precision, double precision, integer, text) to anon, authenticated;
grant execute on function notif_mon_abonnement(text) to anon, authenticated;
grant execute on function notif_desabonner(text) to anon, authenticated;
-- Appelées par le SERVEUR (routes /api, client sans session : rôle anon).
-- Protégées par le secret partagé (vigie_secret_notif_ok) ou le code de
-- modérateur : ne jamais les réserver à « authenticated », sinon plus aucune
-- notification ne part (panne constatée le 09/12/2026).
grant execute on function notif_destinataires(text, uuid) to anon, authenticated;
grant execute on function notif_echecs(text, text[]) to anon, authenticated;
revoke execute on function moderation_alertes_activer(text, text, text, text) from public, anon;
grant execute on function moderation_alertes_activer(text, text, text, text) to authenticated;
revoke execute on function moderation_alertes_etat(text, text) from public, anon;
grant execute on function moderation_alertes_etat(text, text) to authenticated;
revoke execute on function moderation_alertes_desactiver(text, text) from public, anon;
grant execute on function moderation_alertes_desactiver(text, text) to authenticated;
grant execute on function moderation_alertes_destinataires(text) to anon, authenticated;
grant execute on function moderation_alertes_echecs(text, text[]) to anon, authenticated;
-- Chiffres d'utilisation : comptage avec une session seulement ; lecture
-- des totaux avec un code de modérateur.
revoke execute on function vigie_presence(text) from public, anon;
grant execute on function vigie_presence(text) to authenticated;
revoke execute on function moderation_statistiques(text) from public, anon;
grant execute on function moderation_statistiques(text) to authenticated;

-- Annonces générales : lecture pour tous ; publication et retrait avec le
-- code d'un modérateur ; destinataires avec le secret du serveur d'envoi.
grant execute on function annonces_actives() to anon, authenticated;
revoke execute on function moderation_annonce_publier(text, text, text, text, int, boolean) from public, anon;
grant execute on function moderation_annonce_publier(text, text, text, text, int, boolean) to authenticated;
revoke execute on function moderation_annonce_retirer(text, uuid) from public, anon;
grant execute on function moderation_annonce_retirer(text, uuid) to authenticated;
revoke execute on function moderation_annonces(text) from public, anon;
grant execute on function moderation_annonces(text) to authenticated;
grant execute on function annonce_destinataires(text, uuid) to anon, authenticated;

-- Résumé automatique : les fonctions internes ne s'appellent pas depuis
-- l'appli ; le serveur lit et écrit avec le secret ; essai avec un code de
-- modérateur.
revoke execute on function vigie_demander_resume(uuid) from public, anon, authenticated;
revoke execute on function vigie_ia_active() from public, anon, authenticated;
revoke execute on function vigie_ia_max_heure() from public, anon, authenticated;
revoke execute on function vigie_abonnements_max_heure() from public, anon, authenticated;
revoke execute on function vigie_ia_quota_ok() from public, anon, authenticated;
grant execute on function ia_temoignages(text, uuid) to anon, authenticated;
grant execute on function ia_enregistrer_resume(text, uuid, text, int, timestamptz) to anon, authenticated;
grant execute on function moderation_ia_essai(text) to anon, authenticated;
-- Point route : seulement avec une session (anonyme) Supabase.
revoke execute on function vigie_ia_point_route_max_heure() from public, anon, authenticated;
revoke execute on function ia_point_route_preparer(uuid[]) from public, anon;
grant execute on function ia_point_route_preparer(uuid[]) to authenticated;
revoke execute on function vigie_ia_photo_max_heure() from public, anon, authenticated;
revoke execute on function ia_photo_autoriser() from public, anon;
grant execute on function ia_photo_autoriser() to authenticated;
-- Erreurs des téléphones : envoi pour tous (même sans session : l'appli
-- peut planter avant), lecture avec un code de modérateur.
revoke execute on function vigie_texte_erreur(text, int) from public, anon, authenticated;
grant execute on function vigie_erreur_signaler(text, text, text) to anon, authenticated;
revoke execute on function moderation_erreurs(text) from public, anon;
grant execute on function moderation_erreurs(text) to authenticated;
-- Trajet favori : réglage avec l'adresse d'abonnement du téléphone (comme
-- les alertes) ; point sur le trajet ouvert à tous (la carte est publique) ;
-- calcul d'itinéraire avec une session ; envois avec le secret du serveur.
revoke execute on function vigie_trajet_ligne(jsonb) from public, anon, authenticated;
revoke execute on function vigie_trajet_heure(text) from public, anon, authenticated;
revoke execute on function vigie_trajet_departs(int, time, time, timestamptz) from public, anon, authenticated;
revoke execute on function vigie_trajets_dus(timestamptz) from public, anon, authenticated;
revoke execute on function vigie_trajets_appeler() from public, anon, authenticated;
revoke execute on function vigie_signal_fin_alerte() from public, anon, authenticated;
grant execute on function trajet_enregistrer(text, jsonb, int, text, text, boolean) to anon, authenticated;
grant execute on function trajet_mon(text) to anon, authenticated;
revoke execute on function trajet_supprimer(text) from public, anon;
grant execute on function trajet_supprimer(text) to authenticated;
grant execute on function trajet_signalements(jsonb) to anon, authenticated;
grant execute on function trajet_memoire_inondations(jsonb) to anon, authenticated;
revoke execute on function trajet_itineraire_autoriser() from public, anon;
grant execute on function trajet_itineraire_autoriser() to authenticated;
grant execute on function trajet_avant_depart(text) to anon, authenticated;
grant execute on function notif_fin_destinataires(text, uuid) to anon, authenticated;

-- ---------------------------------------------------------------------
-- Photos : bucket public en lecture, dépôt réservé aux sessions (anonymes)
-- Supabase, 5 photos par heure au plus, images de 3 Mo maximum (l'appli
-- les réduit à ~300 Ko avant l'envoi).
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('report-photos', 'report-photos', true, 3145728, array['image/jpeg', 'image/webp', 'image/png'])
on conflict (id) do update
set public = true,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- Pas de règle de lecture : le dossier étant public, les liens des photos
-- marchent sans elle. Une règle de lecture permettrait en plus de LISTER
-- tous les fichiers (y compris les photos masquées par la modération).
drop policy if exists "photos lecture publique" on storage.objects;

drop policy if exists "photos upload anonyme" on storage.objects;
create policy "photos upload anonyme"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'report-photos' and public.vigie_photos_recentes() < 5);

-- ---------------------------------------------------------------------
-- Temps réel : seules les tables vigie_signal et vigie_annonce_signal
-- (sans contenu) sont diffusées ;
-- reports ne l'est plus (elle envoyait chaque ligne complète, SOS compris,
-- à tous les téléphones connectés).
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'reports'
    ) then
      alter publication supabase_realtime drop table reports;
    end if;
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'vigie_signal'
    ) then
      alter publication supabase_realtime add table vigie_signal;
    end if;
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'vigie_annonce_signal'
    ) then
      alter publication supabase_realtime add table vigie_annonce_signal;
    end if;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- pg_net : permet à la base de prévenir le serveur d'envoi des alertes.
-- Activé s'il est disponible (c'est le cas sur Supabase).
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  else
    raise notice 'pg_net indisponible : les alertes ne partiront pas.';
  end if;
exception when others then
  raise notice 'pg_net non activé (%) : l''activer dans Database > Extensions.', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- Purge automatique chaque nuit (3 h 15 à Nouméa = 16 h 15 UTC) avec
-- pg_cron, activé ici s'il est disponible (c'est le cas sur Supabase).
-- Sinon : Integrations > Cron dans Supabase, ou lancer à la main
--   select vigie_purger_donnees_appareil();
-- Photos (3 h 30 à Nouméa) : appel de la fonction Supabase purge-photos,
-- avec le même secret que les alertes (vigie_config 'notif_secret').
-- Trajet favori (toutes les 5 min) : points « avant départ » à envoyer.
-- (cron.schedule remplace la tâche du même nom : ré-exécutable.)
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron with schema pg_catalog;
    perform cron.schedule(
      'vigie-purge-donnees-appareil',
      '15 16 * * *',
      'select public.vigie_purger_donnees_appareil()'
    );
    perform cron.schedule(
      'vigie-purge-photos',
      '30 16 * * *',
      $cmd$select net.http_post(
        url := 'https://' || (select valeur from public.vigie_config where cle = 'photo_host')
               || '/functions/v1/purge-photos',
        body := '{}'::jsonb,
        headers := jsonb_build_object(
          'Content-Type', 'application/json',
          'x-vigie-secret', (select valeur from public.vigie_config where cle = 'notif_secret')
        ),
        timeout_milliseconds := 60000
      )$cmd$
    );
    perform cron.schedule(
      'vigie-trajets-avant-depart',
      '*/5 * * * *',
      'select public.vigie_trajets_appeler()'
    );
  else
    raise notice 'pg_cron indisponible : purge automatique non programmée.';
  end if;
exception when others then
  raise notice 'Purge automatique non programmée (%) : l''activer dans Integrations > Cron.', sqlerrm;
end $$;
