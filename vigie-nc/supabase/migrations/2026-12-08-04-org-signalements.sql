-- =====================================================================
-- Vigie NC Organisations — 04 (étape 1b) : signalements PRIVÉS des clients.
--
-- Table org_signalements : ce qu'une organisation note pour elle-même
-- (équipe BTP, agent de commune…). SÉPARÉE de la table publique reports :
--   - jamais lue par la carte publique, l'appli Android ni les alertes
--     (signalements_proches_v3, signalement_detail_v3, statistiques_zone,
--     vigie_signal, notifications ne lisent que reports) ;
--   - aucun déclencheur vers l'appli publique.
-- Mêmes types que les signalements publics, sauf « sos » (le SOS ne publie
-- jamais rien, règle de Patrice du 18/10/2026).
--
-- Comme pour l'étape 1a, rien n'est accessible depuis l'appli tant que les
-- règles d'accès (étape 1c) ne sont pas écrites.
--
-- Ré-exécutable. Retour arrière : 2026-12-08-04-org-signalements-annuler.sql
-- =====================================================================

do $$
begin
  if to_regclass('public.organizations') is null then
    raise exception 'organisations_absentes'
      using hint = 'Lancer d''abord 2026-12-08-02-organisations.sql.';
  end if;
end $$;

create table if not exists org_signalements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references organizations(id) on delete cascade,
  type report_type not null,
  lat double precision not null,
  lng double precision not null,
  -- Calculée par la base depuis lat/lng (recherche par zone, étape 3).
  geom geography(point, 4326)
    generated always as (st_setsrid(st_makepoint(lng, lat), 4326)::geography) stored,
  -- Lieu lisible (« RT1, Dumbéa »).
  lieu text,
  description text,
  -- Suivi interne de l'organisation.
  statut text not null default 'ouvert',
  resolu_le timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint org_signalements_pas_sos check (type::text <> 'sos'),
  constraint org_signalements_en_nc check (vigie_dans_nc(lat, lng)),
  constraint org_signalements_lieu_longueur
    check (lieu is null or char_length(lieu) <= 120),
  constraint org_signalements_description_longueur
    check (description is null or char_length(description) <= 1000),
  constraint org_signalements_statut_valeurs
    check (statut in ('ouvert', 'en_cours', 'resolu')),
  -- « résolu » et sa date vont ensemble.
  constraint org_signalements_resolu_coherent
    check ((statut = 'resolu') = (resolu_le is not null))
);

-- Liste de l'organisation, du plus récent au plus ancien.
create index if not exists org_signalements_org_date_idx
  on org_signalements (organization_id, created_at desc);
-- Recherche par zone (carte du tableau de bord, alertes).
create index if not exists org_signalements_geom_idx
  on org_signalements using gist (geom);

drop trigger if exists trg_org_signalements_updated_at on org_signalements;
create trigger trg_org_signalements_updated_at
  before update on org_signalements
  for each row execute function org_maj_updated_at();

alter table org_signalements enable row level security;
revoke all on org_signalements from anon, authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-04-org-signalements')
on conflict (nom) do nothing;
