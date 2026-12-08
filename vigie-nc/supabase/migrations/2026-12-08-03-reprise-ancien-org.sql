-- =====================================================================
-- Vigie NC Organisations — 03 : reprendre les organisations de l'ANCIEN
-- système (rangé par 01) dans les nouvelles tables (créées par 02).
--
-- Mêmes identifiants, même adresse (slug), même nom. Membres actifs
-- seulement, comptes avec e-mail seulement. Correspondance des rôles :
--   super_admin → owner   org_admin → admin
--   agent       → operator validator → viewer
-- Les tables d'archive ne sont pas modifiées.
-- Ne fait rien sans ancien système. Ré-exécutable (rien n'est doublé).
--
-- Retour arrière : 2026-12-08-03-reprise-ancien-org-annuler.sql
-- =====================================================================

do $reprise$
begin
  if to_regclass('archive_ancien_org.organizations') is null then
    raise notice 'Pas d''ancien système : rien à reprendre.';
    return;
  end if;

  execute $sql$
    insert into organizations (id, slug, nom, categorie, statut, created_at)
    select o.id, o.slug, o.name,
           case when o.type in ('commune', 'province', 'btp', 'transporteur',
                                'entreprise', 'media') then o.type else 'autre' end,
           case when o.is_active then 'actif' else 'suspendu' end,
           o.created_at
    from archive_ancien_org.organizations o
    on conflict do nothing
  $sql$;

  execute $sql$
    insert into memberships (organization_id, user_id, role, created_at)
    select m.organization_id, m.user_id,
           (case m.role::text
              when 'super_admin' then 'owner'
              when 'org_admin' then 'admin'
              when 'agent' then 'operator'
              else 'viewer' end)::org_role,
           m.created_at
    from archive_ancien_org.memberships m
    join organizations o on o.id = m.organization_id
    join auth.users u on u.id = m.user_id and not coalesce(u.is_anonymous, false)
    where m.is_active
    on conflict do nothing
  $sql$;

  -- Abonnement « pilote » facturé à la main, comme point de départ.
  insert into subscriptions (organization_id, plan, statut, mode_paiement)
  select o.id, 'decouverte', 'pilote', 'manuel'
  from organizations o
  where o.id in (select id from archive_ancien_org.organizations)
  on conflict do nothing;
end
$reprise$;

insert into vigie_migrations (nom) values ('2026-12-08-03-reprise-ancien-org')
on conflict (nom) do nothing;
