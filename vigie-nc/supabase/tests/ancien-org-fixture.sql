-- =====================================================================
-- Copie MINIATURE de l'ancien système « organisations » trouvé dans la
-- base de production (créé vers le 19/11/2026, absent du dépôt), pour
-- essayer 2026-12-08-01 (ranger), 03 (reprise) et leurs retours arrière.
-- Mêmes noms de tables, types, fonctions, règles et droits qu'en
-- production, en plus court. À lancer APRÈS schema.sql, dans une base
-- d'essai seulement. Ne JAMAIS lancer sur le vrai projet.
-- =====================================================================

create type user_role as enum ('super_admin', 'org_admin', 'agent', 'validator');
create type alert_status as enum ('draft', 'published', 'paused', 'resolved');
create type incident_status as enum ('pending', 'confirmed', 'rejected', 'resolved');
create type incident_type as enum ('accident', 'inondation', 'route_coupee', 'travaux', 'obstacle', 'autre');

create table organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique,
  type text not null default 'commune',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table memberships (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role user_role not null default 'agent',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, user_id)
);

create table organization_zones (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references organizations(id) on delete cascade
);

create table citizen_reports (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references organizations(id) on delete cascade,
  incident_type incident_type not null default 'autre',
  status incident_status not null default 'pending',
  updated_at timestamptz not null default now()
);

create table official_alerts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references organizations(id) on delete cascade,
  incident_type incident_type not null default 'autre',
  status alert_status not null default 'draft',
  updated_at timestamptz not null default now()
);

create table alert_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references organizations(id) on delete cascade
);

create function set_updated_at() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end; $$;
create trigger organizations_updated_at before update on organizations
  for each row execute function set_updated_at();

create function is_org_member(check_org_id uuid) returns boolean
language sql stable security definer as $$
  select exists (select 1 from memberships
                 where organization_id = check_org_id and user_id = auth.uid() and is_active)
$$;

create function has_org_role(check_org_id uuid, allowed_roles user_role[]) returns boolean
language sql stable security definer as $$
  select exists (select 1 from memberships
                 where organization_id = check_org_id and user_id = auth.uid()
                   and is_active and role = any (allowed_roles))
$$;

create function get_organization_stats(check_org_id uuid) returns bigint
language sql stable as $$ select count(*) from citizen_reports where organization_id = check_org_id $$;

alter table organizations enable row level security;
alter table memberships enable row level security;
alter table citizen_reports enable row level security;
alter table official_alerts enable row level security;
create policy "Members can read their organization" on organizations
  for select using (is_org_member(id));
create policy "Members can read organization members" on memberships
  for select using (is_org_member(organization_id));
create policy "Anyone can create a citizen report" on citizen_reports
  for insert to anon, authenticated
  with check (organization_id in (select id from organizations where is_active));
create policy "Anyone can read published alerts" on official_alerts
  for select to anon, authenticated
  using (status = 'published' or is_org_member(organization_id));

grant select, insert, update, delete on organizations, memberships, organization_zones,
  citizen_reports, official_alerts, alert_events to authenticated;
grant insert on citizen_reports to anon;
grant select on official_alerts to anon;

-- Données : la commune « paita » et ses membres.
insert into auth.users (id, is_anonymous) values
  ('00000000-0000-0000-0000-00000000a001', false),  -- super_admin actif
  ('00000000-0000-0000-0000-00000000a002', false),  -- super_admin actif
  ('00000000-0000-0000-0000-00000000a003', false),  -- org_admin INACTIF
  ('00000000-0000-0000-0000-00000000a004', true);   -- session anonyme
insert into organizations (id, name, slug, type) values
  ('00000000-0000-0000-0000-0000000000b1', 'Païta', 'paita', 'commune'),
  ('00000000-0000-0000-0000-0000000000b2', 'Essai fermé', 'essai-ferme', 'gendarmerie');
update organizations set is_active = false where slug = 'essai-ferme';
insert into memberships (organization_id, user_id, role, is_active) values
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000a001', 'super_admin', true),
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000a002', 'super_admin', true),
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000a003', 'org_admin', false),
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000a004', 'agent', true);
