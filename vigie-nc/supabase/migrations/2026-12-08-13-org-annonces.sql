-- =====================================================================
-- Vigie NC Organisations · LA MAIRIE PUBLIE UNE ANNONCE (décisions « 1a,
-- 2a, 3a » de Patrice du 09/12/2026). Depuis son espace, une commune ou une
-- province publie une annonce (bandeau en haut de l'appli) :
--   - vue seulement DANS son territoire officiel (position du téléphone,
--     sinon sa « Ma zone » ; vérifié sur le téléphone : migration 12) ;
--   - source affichée : le nom de l'espace, choisi par la base (personne
--     ne peut se faire passer pour une autre mairie) ;
--   - propriétaires, admins et opérateurs d'un espace ACTIF rattaché à un
--     territoire ; niveaux info / vigilance / urgence ; 1 à 72 heures ;
--   - notification facultative (pas pour une info) aux abonnés dont la
--     zone d'alerte touche le territoire ;
--   - 10 annonces par 24 heures et par espace, dont 3 avec notification ;
--     qui a publié est noté (org_publications), jamais montré au public.
-- L'Espace Pro (/pro) et ses annonces ne changent pas.
-- Ré-exécutable. Retour arrière : 2026-12-08-13-org-annonces-annuler.sql
-- À lancer APRÈS 11 et 12. Résultat attendu : « Success. No rows returned ».
-- =====================================================================

do $fk$
begin
  if not exists (select 1 from pg_constraint where conname = 'annonces_organization_fk') then
    alter table annonces add constraint annonces_organization_fk
      foreign key (organization_id) references organizations(id) on delete set null;
  end if;
end
$fk$;
create index if not exists annonces_organization_idx on annonces (organization_id, created_at desc)
  where organization_id is not null;

-- Journal de l'espace : aussi les annonces.
alter table org_publications add column if not exists annonce_id uuid references annonces(id) on delete set null;
alter table org_publications drop constraint if exists org_publications_action_check;
alter table org_publications add constraint org_publications_action_check
  check (action in ('publier', 'terminer', 'annonce_publier', 'annonce_retirer'));

create or replace function org_annonce_publier(
  p_org uuid,
  p_niveau text,
  p_texte text,
  p_duree_h int default 6,
  p_notifier boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_org organizations%rowtype;
  v_texte text := vigie_texte_annonce(p_texte);
  v_notifier boolean := coalesce(p_notifier, false);
  v_lat double precision;
  v_lng double precision;
  v_rayon int;
  v_g geometry;
  v_centre geometry;
  v_id uuid;
  v_url text;
  v_secret text;
begin
  if not org_peut(p_org, array['owner', 'admin', 'operator']::org_role[]) then
    raise exception 'acces_refuse';
  end if;
  select * into v_org from organizations where id = p_org;
  if v_org.commune_code is null and v_org.province is null then
    raise exception 'territoire_requis';
  end if;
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
  if (select count(*) from annonces
      where organization_id = p_org and created_at > now() - interval '24 hours') >= 10 then
    raise exception 'trop_d_annonces';
  end if;
  if v_notifier
     and (select count(*) from annonces
          where organization_id = p_org and notifier and created_at > now() - interval '24 hours') >= 3 then
    raise exception 'trop_de_notifications';
  end if;

  -- Cercle qui contient tout le territoire (+ 300 m, comme la marge du
  -- téléphone) : premier tri rapide, et seul tri des anciennes versions.
  -- Centre calculé UNE fois (dans une seule requête, Postgres le refaisait
  -- pour chaque point : plusieurs minutes pour la province Sud).
  select st_collect(geom) into v_g from communes_nc
   where code = v_org.commune_code or province = v_org.province;
  if v_g is null then
    raise exception 'territoire_inconnu';
  end if;
  v_centre := st_centroid(st_minimumboundingcircle(v_g));
  v_lat := st_y(v_centre);
  v_lng := st_x(v_centre);
  select ceil(max(st_distance(v_centre::geography, (d.dp).geom::geography)))::int + 300
    into v_rayon
    from (select st_dumppoints(v_g) as dp) d;

  insert into annonces (niveau, texte, source, expires_at, notifier,
                        organization_id, commune_code, province, zone_lat, zone_lng, zone_rayon_m)
  values (p_niveau, v_texte, left(v_org.nom, 60), now() + make_interval(hours => p_duree_h), v_notifier,
          p_org, v_org.commune_code, case when v_org.commune_code is null then v_org.province end,
          v_lat, v_lng, v_rayon)
  returning id into v_id;

  insert into org_publications (organization_id, annonce_id, user_id, action, detail)
  values (p_org, v_id, v_uid, 'annonce_publier',
          p_niveau || case when v_notifier then ' · notifiée' else '' end);

  -- Notification : le serveur d'envoi est prévenu (comme pour /pro). Sans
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
        null;
      end;
    end if;
  end if;

  return jsonb_build_object(
    'id', v_id,
    'notifiee', exists (select 1 from annonces where id = v_id and notifie_at is not null)
  );
end;
$$;

-- Annonces de l'espace (7 derniers jours, et en cours), qui les a publiées
-- (membres seulement), compteurs du jour et nombre d'abonnés du territoire.
create or replace function org_annonces_liste(p_org uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_org organizations%rowtype;
begin
  perform org_compte_requis();
  if not org_est_membre(p_org) then raise exception 'acces_refuse'; end if;
  select * into v_org from organizations where id = p_org;
  return jsonb_build_object(
    'annonces', (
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
          'par', (select lower(u.email) from org_publications j join auth.users u on u.id = j.user_id
                   where j.annonce_id = a.id and j.action = 'annonce_publier'
                   order by j.created_at limit 1)
        ) order by a.created_at desc), '[]'::jsonb)
      from (select * from annonces
             where organization_id = p_org
               and (created_at > now() - interval '7 days' or (retiree_at is null and expires_at > now()))
             order by created_at desc
             limit 50) a),
    'publiees_24h', (select count(*) from annonces
                     where organization_id = p_org and created_at > now() - interval '24 hours'),
    'notifiees_24h', (select count(*) from annonces
                      where organization_id = p_org and notifier and created_at > now() - interval '24 hours'),
    'abonnes', case when v_org.commune_code is null and v_org.province is null then 0 else
      (select count(*) from push_abonnements p
        where vigie_zone_touche_annonce(null, v_org.commune_code,
                                        case when v_org.commune_code is null then v_org.province end,
                                        p.lat, p.lng, p.rayon_km * 1000)) end
  );
end;
$$;

-- Retirer une annonce de l'espace avant l'heure prévue.
create or replace function org_annonce_retirer(p_org uuid, p_annonce_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
begin
  if not org_peut(p_org, array['owner', 'admin', 'operator']::org_role[]) then
    raise exception 'acces_refuse';
  end if;
  update annonces
     set retiree_at = coalesce(retiree_at, now())
   where id = p_annonce_id and organization_id = p_org;
  if not found then
    raise exception 'annonce_introuvable';
  end if;
  insert into org_publications (organization_id, annonce_id, user_id, action)
  values (p_org, p_annonce_id, v_uid, 'annonce_retirer');
  return jsonb_build_object('ok', true);
end;
$$;

revoke execute on function org_annonce_publier(uuid, text, text, int, boolean) from public, anon;
grant execute on function org_annonce_publier(uuid, text, text, int, boolean) to authenticated;
revoke execute on function org_annonces_liste(uuid) from public, anon;
grant execute on function org_annonces_liste(uuid) to authenticated;
revoke execute on function org_annonce_retirer(uuid, uuid) from public, anon;
grant execute on function org_annonce_retirer(uuid, uuid) to authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-13-org-annonces')
on conflict (nom) do nothing;
