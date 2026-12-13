-- =====================================================================
-- Vigie NC Organisations — 17 : RAPPORT DU TERRITOIRE (décision de
-- Patrice du 13/12/2026 : premier service IA payant, formule Pro ; ouvert
-- pendant l'essai de 30 jours).
--
-- Chaque lundi à 6 h (Nouméa) et à la demande (« Point de situation »
-- des 6 dernières heures), la base CALCULE les chiffres du territoire de
-- l'espace (org_rapport_donnees) ; le serveur (/api/org/rapport) demande
-- seulement à l'IA de les mettre en phrases, puis enregistre le texte
-- (org_rapport_enregistrer, secret du serveur). L'IA ne fournit jamais un
-- chiffre : l'écran les lit dans `donnees`.
--
-- Ce qui part à l'IA : types, lieux, dates, nombres, sources officielles.
-- Jamais de texte écrit par un citoyen (description), de photo, de SOS,
-- de position de personne ni d'identité.
--
-- Qui : propriétaire, admin ou opérateur demandent ; tous les membres
-- lisent. Abonnement valide ET formule Pro / Entreprise, ou essai, ou
-- pilote (org_rapport_inclus). 10 rapports par 24 h et par espace, 100
-- par heure pour toute la base (clé 'ia_rapport_max_heure'), interrupteur
-- 'ia_rapport' = 'non' (et 'ia_resume' commun). Rapports gardés 12 mois.
--
-- Ré-exécutable. Retour arrière : 2026-12-13-17-rapport-territoire-annuler.sql
-- À lancer APRÈS 16. Résultat attendu : « Success. No rows returned ».
-- =====================================================================

do $$
begin
  if to_regprocedure('public.org_exiger_abonnement(uuid)') is null
     or to_regprocedure('public.org_dans_territoire(uuid,double precision,double precision,integer)') is null
     or to_regprocedure('public.vigie_ia_active()') is null then
    raise exception 'migrations_precedentes_absentes'
      using hint = 'Lancer d''abord schema.sql et les migrations 01 à 16.';
  end if;
end $$;

create table if not exists org_rapports (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references organizations (id) on delete cascade,
  genre text not null check (genre in ('semaine', 'situation')),
  debut timestamptz not null,
  fin timestamptz not null,
  donnees jsonb not null,
  texte jsonb check (texte is null or octet_length(texte::text) <= 20000),
  statut text not null default 'en_cours' check (statut in ('en_cours', 'pret', 'echec')),
  modele text,
  demande_par uuid,
  created_at timestamptz not null default now(),
  ecrit_at timestamptz
);
create index if not exists org_rapports_org_idx on org_rapports (organization_id, created_at desc);
alter table org_rapports enable row level security;
revoke all on org_rapports from public, anon, authenticated;

create or replace function org_rapports_max_jour() returns int
language sql immutable as $$ select 10 $$;

create or replace function org_rapport_max_heure()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select least(greatest(coalesce(
    (select case when valeur ~ '^[0-9]{1,5}$' then valeur::int end
     from vigie_config where cle = 'ia_rapport_max_heure'),
    100), 1), 10000);
$$;

-- Formule qui comprend le rapport (décision de Patrice du 13/12/2026).
-- ⚠️ Aligné sur rapportInclus de lib/rapport.ts.
create or replace function org_rapport_inclus(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select coalesce((
    select org_abonnement_acces(s.statut, s.periode_fin) > now()
           and (s.statut in ('essai', 'pilote') or s.plan in ('pro', 'entreprise'))
      from subscriptions s where s.organization_id = p_org), false)
$$;

-- Les chiffres du territoire entre p_debut et p_fin. Les lieux sont ceux
-- de la carte publique ; jamais de description, de photo ni de SOS.
create or replace function org_rapport_donnees(p_org uuid, p_debut timestamptz, p_fin timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  with
    terr as (
      select st_union(c.geom)::geography as g
        from organizations o
        join communes_nc c on c.code = o.commune_code or c.province = o.province
       where o.id = p_org
    ),
    dans as (
      select r.*
        from reports r, terr t
       where r.type::text <> 'sos'
         and r.created_at > p_fin - interval '120 days'
         and r.created_at <= p_fin
         and st_dwithin(t.g, r.geom, 300)
    ),
    periode as (select * from dans where created_at > p_debut),
    avant as (select * from dans
               where created_at > p_debut - (p_fin - p_debut) and created_at <= p_debut),
    cats as (
      select t, sum(n)::int as n, sum(a)::int as avant from (
        select type::text t, 1 n, 0 a from periode
        union all select type::text, 0, 1 from avant) x
       group by t
    ),
    -- Endroits qui reviennent (90 jours) : rattachés au plus ancien
    -- signalement du même type à moins de 400 m.
    rep as (
      select d.*, (select q.id from dans q
                    where q.type = d.type and q.created_at > p_fin - interval '90 days'
                      and st_dwithin(q.geom, d.geom, 400)
                    order by q.created_at, q.id limit 1) as ancre
        from dans d
       where d.created_at > p_fin - interval '90 days'
         and d.type::text not in ('trafic_dense', 'meteo')
    ),
    repetes as (
      select (array_agg(type::text))[1] as type,
             (array_agg(left(lieu, 80) order by created_at desc) filter (where lieu is not null))[1] as lieu,
             count(distinct vigie_jour_local(created_at))::int as fois,
             count(*)::int as signalements,
             max(created_at) as derniere
        from rep group by ancre
      having count(distinct vigie_jour_local(created_at)) >= 2
       order by 3 desc, 5 desc limit 8
    ),
    encours as (
      select type::text as type, left(lieu, 80) as lieu, created_at as depuis,
             case when source_officielle is not null then 'verifie'
                  when confirmations + (case when relais_source is null then 1 else 0 end) >= 2 then 'plusieurs'
                  when relais_source is not null then 'relaye'
                  else 'signale' end as niveau,
             (source_officielle is not null) as officiel
        from dans
       where vigie_est_danger(type) and resolved_at is null and expires_at > p_fin
       order by created_at desc limit 15
    ),
    chantiers as (
      select left(lieu, 80) as lieu, fin_annoncee as fin, left(source_officielle, 80) as source
        from reports r, terr t
       where r.type::text = 'travaux' and r.resolved_at is null
         and r.created_at <= p_fin and r.expires_at > p_fin
         and st_dwithin(t.g, r.geom, 300)
       order by r.fin_annoncee nulls last limit 15
    )
  select jsonb_build_object(
    'territoire', (select coalesce(c.nom, org_nom_province(o.province))
                     from organizations o left join communes_nc c on c.code = o.commune_code
                    where o.id = p_org),
    'debut', p_debut,
    'fin', p_fin,
    'total', (select count(*) from periode),
    'total_avant', (select count(*) from avant),
    'categories', coalesce((select jsonb_agg(jsonb_build_object('type', t, 'n', n, 'avant', avant)
                                             order by n desc, t) from cats), '[]'),
    'repetes', coalesce((select jsonb_agg(to_jsonb(r)) from repetes r), '[]'),
    'en_cours', coalesce((select jsonb_agg(to_jsonb(e)) from encours e), '[]'),
    'chantiers', coalesce((select jsonb_agg(to_jsonb(c)) from chantiers c), '[]'),
    'publications', (select count(*) from org_publications
                      where organization_id = p_org and action = 'publier'
                        and created_at > p_debut and created_at <= p_fin),
    'annonces', (select count(*) from org_publications
                  where organization_id = p_org and action = 'annonce_publier'
                    and created_at > p_debut and created_at <= p_fin),
    'prives_ouverts', (select count(*) from org_signalements
                        where organization_id = p_org and statut <> 'resolu')
  )
$$;

-- Un membre (propriétaire, admin, opérateur) demande un rapport. Renvoie
-- son identifiant et les chiffres ; le serveur fait écrire le texte.
create or replace function org_rapport_demander(p_org uuid, p_genre text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid uuid := org_compte_requis();
  v_debut timestamptz;
  v_id uuid;
  v_donnees jsonb;
begin
  if p_genre not in ('semaine', 'situation') then
    raise exception 'genre_invalide';
  end if;
  if not org_peut(p_org, array['owner', 'admin', 'operator']::org_role[]) then
    raise exception 'acces_refuse';
  end if;
  perform org_exiger_abonnement(p_org);
  if not org_rapport_inclus(p_org) then
    raise exception 'formule_pro_requise';
  end if;
  if not exists (select 1 from organizations
                  where id = p_org and (commune_code is not null or province is not null)) then
    raise exception 'territoire_requis';
  end if;
  if not vigie_ia_active()
     or coalesce((select valeur from vigie_config where cle = 'ia_rapport'), 'oui') = 'non' then
    raise exception 'ia_coupee';
  end if;
  if exists (select 1 from org_rapports where organization_id = p_org and statut = 'en_cours'
              and created_at > now() - interval '2 minutes') then
    raise exception 'rapport_en_cours';
  end if;
  if (select count(*) from org_rapports where organization_id = p_org
       and created_at > now() - interval '24 hours') >= org_rapports_max_jour() then
    raise exception 'trop_de_rapports';
  end if;
  if (select count(*) from org_rapports
       where created_at > now() - interval '1 hour') >= org_rapport_max_heure() then
    raise exception 'ia_quota';
  end if;

  v_debut := now() - case when p_genre = 'situation' then interval '6 hours' else interval '7 days' end;
  v_donnees := org_rapport_donnees(p_org, v_debut, now());
  insert into org_rapports (organization_id, genre, debut, fin, donnees, demande_par)
  values (p_org, p_genre, v_debut, now(), v_donnees, v_uid)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'genre', p_genre, 'donnees', v_donnees);
end;
$$;

-- Le serveur enregistre le texte écrit par l'IA (null = échec : les
-- chiffres restent lisibles).
create or replace function org_rapport_enregistrer(p_secret text, p_id uuid, p_texte jsonb, p_modele text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  if p_texte is not null and (jsonb_typeof(p_texte) <> 'object' or octet_length(p_texte::text) > 20000) then
    raise exception 'texte_invalide';
  end if;
  update org_rapports
     set texte = p_texte,
         statut = case when p_texte is null then 'echec' else 'pret' end,
         modele = left(p_modele, 40),
         ecrit_at = now()
   where id = p_id and statut = 'en_cours';
  return found;
end;
$$;

-- Rapports de la semaine dus (lundi, appelé par le serveur toutes les
-- 10 min entre 6 h et 8 h, heure de Nouméa) : 3 au plus par appel.
create or replace function org_rapports_hebdo_preparer(p_secret text)
returns table (id uuid, genre text, donnees jsonb)
language plpgsql
security definer
set search_path = public, extensions
as $$
#variable_conflict use_column
declare
  v_org uuid;
begin
  if not vigie_secret_notif_ok(p_secret) then
    raise exception 'secret_invalide';
  end if;
  delete from org_rapports r where r.created_at < now() - interval '12 months';
  update org_rapports r set statut = 'echec'
   where r.statut = 'en_cours' and r.created_at < now() - interval '15 minutes';
  if not vigie_ia_active()
     or coalesce((select valeur from vigie_config where cle = 'ia_rapport'), 'oui') = 'non' then
    return;
  end if;
  for v_org in
    select o.id from organizations o
     where o.statut = 'actif' and (o.commune_code is not null or o.province is not null)
       and org_rapport_inclus(o.id)
       and not exists (select 1 from org_rapports x where x.organization_id = o.id
                        and x.genre = 'semaine' and x.demande_par is null
                        and x.created_at > now() - interval '6 days')
     order by o.created_at limit 3
  loop
    insert into org_rapports (organization_id, genre, debut, fin, donnees)
    values (v_org, 'semaine', now() - interval '7 days', now(),
            org_rapport_donnees(v_org, now() - interval '7 days', now()))
    returning org_rapports.id, org_rapports.genre, org_rapports.donnees into id, genre, donnees;
    return next;
  end loop;
end;
$$;

-- Les rapports de l'espace (12 mois, 60 au plus), pour tous ses membres.
create or replace function org_rapports_liste(p_org uuid)
returns table (id uuid, genre text, debut timestamptz, fin timestamptz, statut text,
               donnees jsonb, texte jsonb, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
#variable_conflict use_column
begin
  perform org_compte_requis();
  if not org_est_membre(p_org) then raise exception 'acces_refuse'; end if;
  return query
    select r.id, r.genre, r.debut, r.fin, r.statut, r.donnees, r.texte, r.created_at
      from org_rapports r
     where r.organization_id = p_org
     order by r.created_at desc limit 60;
end;
$$;

-- Appel du serveur par pg_cron, seulement s'il y a des rapports dus.
create or replace function vigie_rapports_appeler()
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_url text;
  v_secret text;
begin
  if not exists (
    select 1 from organizations o
     where o.statut = 'actif' and (o.commune_code is not null or o.province is not null)
       and org_rapport_inclus(o.id)
       and not exists (select 1 from org_rapports x where x.organization_id = o.id
                        and x.genre = 'semaine' and x.demande_par is null
                        and x.created_at > now() - interval '6 days')) then
    return;
  end if;
  select valeur into v_url from vigie_config where cle = 'rapport_url';
  if v_url is null then
    select regexp_replace(valeur, '/api/notifier/?$', '/api/org/rapport/hebdo')
      into v_url from vigie_config where cle = 'notif_url';
    if v_url !~ '/api/org/rapport/hebdo$' then v_url := null; end if;
  end if;
  select valeur into v_secret from vigie_config where cle = 'notif_secret';
  if v_url is null or v_secret is null then return; end if;
  begin
    perform net.http_post(
      url := v_url,
      body := '{}'::jsonb,
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-vigie-secret', v_secret),
      timeout_milliseconds := 60000
    );
  exception when others then
    null; -- pg_net absent ou en panne : prochain essai dans 10 min
  end;
end;
$$;

revoke execute on function org_rapports_max_jour() from public, anon;
revoke execute on function org_rapport_max_heure() from public, anon, authenticated;
revoke execute on function org_rapport_inclus(uuid) from public, anon, authenticated;
revoke execute on function org_rapport_donnees(uuid, timestamptz, timestamptz) from public, anon, authenticated;
revoke execute on function vigie_rapports_appeler() from public, anon, authenticated;
revoke execute on function org_rapport_demander(uuid, text) from public, anon;
grant execute on function org_rapport_demander(uuid, text) to authenticated;
revoke execute on function org_rapports_liste(uuid) from public, anon;
grant execute on function org_rapports_liste(uuid) to authenticated;
-- Appelées par le serveur (client sans session = anon), protégées par le secret.
grant execute on function org_rapport_enregistrer(text, uuid, jsonb, text) to anon, authenticated;
grant execute on function org_rapports_hebdo_preparer(text) to anon, authenticated;

-- Lundi 6 h à 8 h, heure de Nouméa (UTC+11, pas d'heure d'été) = dimanche
-- 19 h à 21 h UTC, toutes les 10 minutes.
do $cron$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute $q$select cron.schedule('vigie-rapports-hebdo', '*/10 19-20 * * 0',
                                    'select public.vigie_rapports_appeler()')$q$;
  end if;
end
$cron$;

insert into vigie_migrations (nom) values ('2026-12-13-17-rapport-territoire')
on conflict (nom) do nothing;
