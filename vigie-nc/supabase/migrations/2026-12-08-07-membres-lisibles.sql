-- =====================================================================
-- Vigie NC Organisations · étape 2c · liste des MEMBRES lisible : adresse
-- e-mail et rôle de chaque membre, pour les membres de l'organisation
-- seulement (la table auth.users n'est jamais ouverte à l'appli).
-- Ré-exécutable. Retour arrière : 2026-12-08-07-membres-lisibles-annuler.sql
-- À lancer APRÈS 05.
-- =====================================================================

create or replace function org_membres(p_org uuid)
returns table (user_id uuid, email text, role org_role, membre_depuis timestamptz, est_moi boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform org_compte_requis();
  if not org_est_membre(p_org) then
    raise exception 'acces_refuse';
  end if;
  return query
    select m.user_id, lower(u.email)::text, m.role, m.created_at, m.user_id = auth.uid()
      from memberships m
      join auth.users u on u.id = m.user_id
     where m.organization_id = p_org
     order by case m.role when 'owner' then 0 when 'admin' then 1 when 'operator' then 2 else 3 end,
              lower(u.email);
end;
$$;

revoke execute on function org_membres(uuid) from public, anon;
grant execute on function org_membres(uuid) to authenticated;

insert into vigie_migrations (nom) values ('2026-12-08-07-membres-lisibles')
on conflict (nom) do nothing;
