-- =====================================================================
-- Vigie NC Organisations · étape 3a · LA MAIRIE PUBLIE (décision de
-- Patrice du 08/12/2026, « 2a ») : depuis son espace, une commune ou une
-- province met un point « Vérifié » sur la carte PUBLIQUE, dans son
-- territoire officiel (étape 2d). Les habitants le voient, et ceux dont la
-- zone d'alerte touche le point sont prévenus pour un danger (même chemin
-- que les points de l'Espace Pro : déclencheur trg_vigie_notification).
--   - propriétaires, admins et opérateurs d'un espace ACTIF rattaché à une
--     commune ou une province ; jamais hors du territoire (300 m de marge
--     pour les routes de bord de mer) ;
--   - source affichée : le nom de l'espace (« Commune de Païta ») ; le nom
--     de la personne n'est jamais montré au public, mais noté pour
--     l'espace (org_publications) ;
--   - 50 publications par 24 heures et par espace ; terminer un point
--     publié par l'espace.
-- L'Espace Pro (codes modérateurs) reste inchangé (décision « 3a »).
-- Ré-exécutable. Retour arrière : 2026-12-08-11-org-publier-annuler.sql
-- À lancer APRÈS 09. Résultat attendu : « Success. No rows returned ».
-- =====================================================================

create table if not exists org_publications (
  id bigint generated always as identity primary key,
  organization_id uuid not null references organizations(id) on delete cascade,
  report_id uuid references reports(id) on delete set null,
  user_id uuid,
  action text not null check (action in ('publier', 'terminer')),
  detail text check (detail is null or char_length(detail) <= 200),
  created_at timestamptz not null default now()
);
create index if not exists org_publications_org_idx on org_publications (organization_id, created_at desc);
create index if not exists org_publications_report_idx on org_publications (report_id);
alter table org_publications enable row level security;
revoke all on org_publications from public, anon, authenticated;

-- 50 publications par 24 heures et par espace (indépendant de l'Espace Pro,
-- dont la mise à jour du 08/12 n'est pas forcément passée).
create or replace function org_publications_max_jour()
returns int
language sql
immutable
as $$ select 50 $$;

-- Le point est-il dans le territoire de l'organisation (marge en mètres) ?
create or replace function org_dans_territoire(p_org uuid, p_lat double precision, p_lng double precision,
                                               p_marge_m int default 300)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select p_lat is not null and p_lng is not null and exists (
    select 1
      from organizations o
      join communes_nc c on c.code = o.commune_code or c.province = o.province
     where o.id = p_org
       and st_dwithin(c.geom::geography, st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography, p_marge_m)
  )
$$;

create or replace function org_publier_officiel(
  p_org uuid,
  p_type report_type,
  p_lat double precision,
  p_lng double precision,
  p_lieu text,
  p_description text default null,
  p_duree_h int default 24,
  p_fin date default null,
  p_prevenir boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_org organizations%rowtype;
  v_source text;
  v_lieu text := left(nullif(btrim(regexp_replace(coalesce(p_lieu, ''), E'[\\x01-\\x1f\\x7f]+', ' ', 'g')), ''), 80);
  v_description text := nullif(btrim(regexp_replace(coalesce(p_description, ''), E'[\\x01-\\x1f\\x7f]+', ' ', 'g')), '');
  v_expire timestamptz;
  v_aujourdhui date := vigie_jour_local();
  v_point geography;
  v_rayon int;
  v_existant uuid;
  v_id uuid;
  v_resultat text;
begin
  if not org_peut(p_org, array['owner', 'admin', 'operator']::org_role[]) then
    raise exception 'acces_refuse';
  end if;
  select * into v_org from organizations where id = p_org;
  if v_org.commune_code is null and v_org.province is null then
    raise exception 'territoire_requis';
  end if;
  if p_type is null or p_type::text = 'sos' then
    raise exception 'type_invalide';
  end if;
  if p_lat is null or p_lng is null or not vigie_dans_nc(p_lat, p_lng) then
    raise exception 'position_hors_nc';
  end if;
  if not org_dans_territoire(p_org, p_lat, p_lng) then
    raise exception 'hors_territoire';
  end if;
  if v_lieu is null or char_length(v_lieu) < 2 then
    raise exception 'lieu_manquant';
  end if;
  if v_description is not null and char_length(v_description) > 200 then
    raise exception 'description_trop_longue';
  end if;
  v_source := left(v_org.nom, 60);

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

  if (select count(*) from org_publications
      where organization_id = p_org and action = 'publier'
        and created_at > now() - interval '24 hours') >= org_publications_max_jour() then
    raise exception 'trop_de_publications';
  end if;

  -- Même événement déjà sur la carte tout près (dans le territoire) : il
  -- devient « Vérifié » au lieu d'un doublon.
  v_point := st_setsrid(st_makepoint(p_lng, p_lat), 4326)::geography;
  v_rayon := vigie_rayon_fusion_m(p_type);
  if v_rayon > 0 then
    select r.id into v_existant
    from reports r
    where r.type = p_type
      and r.resolved_at is null
      and r.expires_at > now()
      and st_dwithin(r.geom, v_point, v_rayon)
      and org_dans_territoire(p_org, r.lat, r.lng)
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

  insert into org_publications (organization_id, report_id, user_id, action, detail)
  values (p_org, v_id, v_uid, 'publier',
          left(p_type::text || ' · ' || v_lieu || case when p_prevenir then '' else ' · sans alerte' end, 200));

  return jsonb_build_object('id', v_id, 'resultat', v_resultat, 'source', v_source,
                            'expires_at', (select expires_at from reports where id = v_id));
end;
$$;

-- Points publiés par l'espace : en cours, ou finis depuis moins de 24 h
-- (membres seulement ; qui a publié est visible des membres).
create or replace function org_publications_liste(p_org uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
begin
  perform org_compte_requis();
  if not org_est_membre(p_org) then raise exception 'acces_refuse'; end if;
  return (
    select coalesce(jsonb_agg(to_jsonb(t) order by t.actif desc, t.publie_le desc), '[]'::jsonb)
    from (
      select r.id, r.type, r.lieu, r.description, r.lat, r.lng, r.created_at, r.expires_at,
             r.fin_annoncee, r.confirmations,
             (r.resolved_at is null and r.expires_at > now()) as actif,
             p.publie_le,
             (select lower(u.email) from auth.users u where u.id = p.user_id) as par
        from (select report_id, max(created_at) as publie_le,
                     (array_agg(user_id order by created_at desc))[1] as user_id
                from org_publications
               where organization_id = p_org and action = 'publier' and report_id is not null
               group by report_id) p
        join reports r on r.id = p.report_id
       where r.resolved_at is null and r.expires_at > now()
          or r.expires_at > now() - interval '24 hours'
       order by p.publie_le desc
       limit 100
    ) t
  );
end;
$$;

-- Terminer un point publié par l'espace (il quitte la carte publique).
create or replace function org_terminer_publication(p_org uuid, p_report_id uuid)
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
  if not exists (select 1 from org_publications
                 where organization_id = p_org and report_id = p_report_id and action = 'publier') then
    raise exception 'publication_introuvable';
  end if;
  update reports
     set resolved_at = coalesce(resolved_at, now()),
         expires_at = least(expires_at, now())
   where id = p_report_id;
  insert into org_publications (organization_id, report_id, user_id, action)
  values (p_org, p_report_id, v_uid, 'terminer');
  return jsonb_build_object('ok', true);
end;
$$;

revoke execute on function org_publications_max_jour() from public, anon, authenticated;
revoke execute on function org_dans_territoire(uuid, double precision, double precision, int) from public, anon, authenticated;
revoke execute on function org_publier_officiel(uuid, report_type, double precision, double precision, text, text, int, date, boolean) from public, anon;
grant execute on function org_publier_officiel(uuid, report_type, double precision, double precision, text, text, int, date, boolean) to authenticated;
revoke execute on function org_publications_liste(uuid) from public, anon;
grant execute on function org_publications_liste(uuid) to authenticated;
revoke execute on function org_terminer_publication(uuid, uuid) from public, anon;
grant execute on function org_terminer_publication(uuid, uuid) to authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-11-org-publier')
on conflict (nom) do nothing;
