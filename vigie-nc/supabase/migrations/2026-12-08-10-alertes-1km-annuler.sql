-- =====================================================================
-- Retour arrière de 2026-12-08-10-alertes-1km.sql : les abonnés à 1 km
-- passent à 3 km, avec le lieu arrondi à ~1 km comme les autres ; la
-- distance redevient 3, 5 ou 10 km.
-- =====================================================================

update push_abonnements
   set rayon_km = 3,
       lat = round(lat::numeric, 2)::double precision,
       lng = round(lng::numeric, 2)::double precision,
       updated_at = now()
 where rayon_km = 1;

alter table push_abonnements drop constraint if exists push_abonnements_rayon_km_check;
alter table push_abonnements add constraint push_abonnements_rayon_km_check
  check (rayon_km in (3, 5, 10));

-- RPC : s'abonner (ou changer de lieu / rayon) depuis ce téléphone
create or replace function notif_abonner(
  p_endpoint text,
  p_p256dh text,
  p_auth text,
  p_lat double precision,
  p_lng double precision,
  p_rayon_km int,
  p_nom text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  -- Clés d'un vrai abonnement du navigateur (base64 « url ») : p256dh =
  -- 65 octets (87 caractères), auth = 16 octets (22 caractères).
  if not vigie_endpoint_valide(p_endpoint)
     or p_p256dh is null or p_p256dh !~ '^[A-Za-z0-9_-]{80,100}={0,2}$'
     or p_auth is null or p_auth !~ '^[A-Za-z0-9_-]{16,32}={0,2}$' then
    raise exception 'abonnement_invalide';
  end if;
  if p_lat is null or p_lng is null or not vigie_dans_nc(p_lat, p_lng) then
    raise exception 'position_hors_nc';
  end if;
  if p_rayon_km is null or p_rayon_km not in (3, 5, 10) then
    raise exception 'rayon_invalide';
  end if;
  if not exists (select 1 from push_abonnements where endpoint = p_endpoint)
     and (select count(*) from push_abonnements where created_at > now() - interval '1 hour')
         >= vigie_abonnements_max_heure() then
    raise exception 'abonnements_trop';
  end if;

  insert into push_abonnements (endpoint, p256dh, auth, lat, lng, rayon_km, nom)
  values (
    p_endpoint, p_p256dh, p_auth,
    round(p_lat::numeric, 2)::double precision,
    round(p_lng::numeric, 2)::double precision,
    p_rayon_km,
    left(nullif(btrim(p_nom), ''), 30)
  )
  on conflict (endpoint) do update
    set p256dh = excluded.p256dh,
        auth = excluded.auth,
        lat = excluded.lat,
        lng = excluded.lng,
        rayon_km = excluded.rayon_km,
        nom = excluded.nom,
        updated_at = now();

  return jsonb_build_object('ok', true);
end;
$$;

do $registre$
begin
  if to_regclass('public.vigie_migrations') is not null then
    delete from vigie_migrations where nom = '2026-12-08-10-alertes-1km';
  end if;
end
$registre$;
