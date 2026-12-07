-- =====================================================================
-- Vigie NC — MISE À JOUR « VIGIE NC PRO » (08/12/2026), en une seule partie
-- À lancer dans une requête neuve de l'éditeur SQL Supabase (ré-exécutable
-- sans risque). Même contenu que schema.sql, qui reste le script de référence.
--   - l'Espace Pro (vigie-nc.com/pro) : une commune publie elle-même un
--     point officiel, « Vérifié · <commune> », le prolonge ou le retire ;
--   - ici : moderation_publier_officiel, moderation_publications,
--     moderation_prolonger et leurs droits. Aucune table ne change.
-- Résultat attendu : « Success. No rows returned ».
-- =====================================================================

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

-- Droits : avec le code d'un modérateur (vérifié par chaque fonction).
revoke execute on function vigie_pro_publications_max_jour() from public, anon, authenticated;
grant execute on function moderation_publier_officiel(text, report_type, double precision, double precision, text, text, int, date, boolean, text) to anon, authenticated;
grant execute on function moderation_publications(text) to anon, authenticated;
grant execute on function moderation_prolonger(text, uuid, int) to anon, authenticated;
