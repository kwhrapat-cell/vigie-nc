-- =====================================================================
-- Essais du rangement et de la reprise de l'ancien système (01 et 03),
-- sur la copie miniature ancien-org-fixture.sql. À lancer APRÈS les
-- migrations. Chaque essai qui échoue arrête tout (« Rxx échec : … »).
-- =====================================================================
do $essais_reprise$
declare
  v_n int;
  v_role text;
begin
  -- R1 : l'ancien système est rangé dans archive_ancien_org, données comprises.
  if to_regclass('archive_ancien_org.organizations') is null
     or to_regclass('archive_ancien_org.citizen_reports') is null
     or to_regtype('archive_ancien_org.user_role') is null
     or to_regprocedure('archive_ancien_org.is_org_member(uuid)') is null then
    raise exception 'R1 échec : ancien système pas rangé';
  end if;
  select count(*) into v_n from archive_ancien_org.memberships;
  if v_n <> 4 then raise exception 'R1 échec : % membres dans l''archive au lieu de 4', v_n; end if;
  if to_regprocedure('public.is_org_member(uuid)') is not null
     or to_regtype('public.user_role') is not null
     or to_regclass('public.citizen_reports') is not null then
    raise exception 'R1 échec : des restes de l''ancien système dans public';
  end if;

  -- R2 : l'archive est invisible pour l'appli.
  if has_schema_privilege('anon', 'archive_ancien_org', 'usage')
     or has_schema_privilege('authenticated', 'archive_ancien_org', 'usage') then
    raise exception 'R2 échec : archive accessible depuis l''appli';
  end if;
  if has_table_privilege('anon', 'archive_ancien_org.citizen_reports', 'insert') then
    raise exception 'R2 échec : écriture anonyme encore possible dans l''archive';
  end if;
  if has_function_privilege('authenticated', 'archive_ancien_org.is_org_member(uuid)', 'execute') then
    raise exception 'R2 échec : fonction de l''archive appelable';
  end if;

  -- R3 : « paita » reprise avec le même identifiant, nom et adresse.
  if not exists (select 1 from organizations
                 where id = '00000000-0000-0000-0000-0000000000b1'
                   and slug = 'paita' and nom = 'Païta' and categorie = 'commune'
                   and statut = 'actif') then
    raise exception 'R3 échec : Païta mal reprise';
  end if;
  -- Catégorie inconnue → « autre » ; organisation inactive → « suspendu ».
  if not exists (select 1 from organizations
                 where slug = 'essai-ferme' and categorie = 'autre' and statut = 'suspendu') then
    raise exception 'R3 échec : organisation inactive mal reprise';
  end if;

  -- R4 : les deux super_admin deviennent propriétaires ; ni l'inactif, ni
  -- la session anonyme.
  select count(*) into v_n from memberships
   where organization_id = '00000000-0000-0000-0000-0000000000b1' and role = 'owner';
  if v_n <> 2 then raise exception 'R4 échec : % propriétaires au lieu de 2', v_n; end if;
  select count(*) into v_n from memberships
   where organization_id = '00000000-0000-0000-0000-0000000000b1';
  if v_n <> 2 then raise exception 'R4 échec : % membres repris au lieu de 2', v_n; end if;

  -- R5 : abonnement « pilote » manuel créé.
  if not exists (select 1 from subscriptions
                 where organization_id = '00000000-0000-0000-0000-0000000000b1'
                   and statut = 'pilote' and mode_paiement = 'manuel') then
    raise exception 'R5 échec : abonnement pilote absent';
  end if;

  -- R6 : les modérateurs ne sont pas touchés.
  if to_regclass('public.moderateurs') is null
     or to_regprocedure('public.vigie_moderateur(text)') is null then
    raise exception 'R6 échec : modération touchée';
  end if;

  -- R7 : registre.
  select count(*) into v_n from vigie_migrations
   where nom in ('2026-12-08-01-ranger-ancien-org', '2026-12-08-02-organisations',
                 '2026-12-08-03-reprise-ancien-org');
  if v_n <> 3 then raise exception 'R7 échec : registre incomplet (%)', v_n; end if;

  raise notice 'ESSAIS REPRISE OK (7)';
end
$essais_reprise$;
