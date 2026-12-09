-- =====================================================================
-- Vigie NC · ANNONCES D'UN TERRITOIRE (décisions « 1a, 2a, 3a » de Patrice
-- du 09/12/2026). Partie publique : une annonce peut porter le territoire
-- officiel d'une commune ou d'une province (limites de communes_nc) au
-- lieu d'un cercle. Elle n'est vue que dans ce territoire (le téléphone
-- vérifie lui-même, sans envoyer sa position) et n'est notifiée qu'aux
-- abonnés dont la zone d'alerte le touche.
--   - annonces : colonnes commune_code / province / cercle englobant ;
--   - annonces_actives, annonce_destinataires, moderation_annonces :
--     zone de ces annonces ; moderation_annonce_publier : les limites de
--     /pro ne comptent pas les annonces des espaces.
-- Rien ne change pour les annonces existantes (toute la Calédonie ou
-- périmètre de /pro). Même contenu que schema.sql (référence).
-- Ré-exécutable. Retour arrière : 2026-12-08-12-annonces-territoire-annuler.sql
-- À lancer APRÈS 08 et 09. Résultat attendu : « Success. No rows returned ».
-- =====================================================================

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

revoke execute on function vigie_annonce_zone(text, text, text, text, double precision, double precision, int) from public, anon, authenticated;
revoke execute on function vigie_zone_touche_annonce(text, text, text, double precision, double precision, int) from public, anon, authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-12-annonces-territoire')
on conflict (nom) do nothing;
