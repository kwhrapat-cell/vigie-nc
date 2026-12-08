-- =====================================================================
-- Retour arrière de 2026-12-08-06-creation-reservee.sql : la création
-- d'organisation redevient ouverte à tout compte e-mail (3 par jour),
-- exactement comme après la migration 05. La liste org_createurs est
-- effacée (elle ne contient que des adresses autorisées, rien d'autre).
-- =====================================================================

do $annuler$
begin
  if to_regprocedure('public.org_compte_requis()') is not null then
    execute $f$
      create or replace function org_creer(p_slug text, p_nom text, p_categorie text default 'autre')
      returns uuid
      language plpgsql
      security definer
      set search_path = public, extensions
      as $c$
      declare
        v_uid uuid := org_compte_requis();
        v_org uuid;
      begin
        if (select count(*) from organizations
            where created_by = v_uid and created_at > now() - interval '24 hours') >= 3 then
          raise exception 'trop_de_creations';
        end if;
        insert into organizations (slug, nom, categorie, created_by)
        values (lower(btrim(p_slug)), btrim(p_nom), coalesce(p_categorie, 'autre'), v_uid)
        returning id into v_org;
        insert into memberships (organization_id, user_id, role) values (v_org, v_uid, 'owner');
        insert into subscriptions (organization_id) values (v_org);
        return v_org;
      end;
      $c$
    $f$;
  end if;
end
$annuler$;

drop function if exists org_peut_creer();
drop table if exists org_createurs;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-06-creation-reservee';
  end if;
end
$registre$;
