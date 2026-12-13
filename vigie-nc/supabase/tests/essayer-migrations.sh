#!/usr/bin/env bash
# =====================================================================
# Essai complet des migrations (supabase/migrations/), deux scénarios :
#   1. base NEUVE (comme une installation fraîche) ;
#   2. base avec l'ANCIEN système « organisations » (comme la production),
#      recréé en miniature par ancien-org-fixture.sql.
# Dans chacun : migrations (2 passages : ré-exécutables), essais, retour
# arrière complet, puis réinstallation.
# Utilisé par la vérification GitHub ; marche aussi sur un Postgres local
# (variables PGHOST, PGPORT, PGUSER… et
#  PGOPTIONS='-c search_path=public,extensions').
# Ne JAMAIS lancer sur le vrai projet.
# =====================================================================
set -euo pipefail
cd "$(dirname "$0")/.."   # dossier supabase/

psql_() { psql -q -v ON_ERROR_STOP=1 -1 "$@"; }
installer() {
  for f in $(ls migrations/*.sql | grep -v -- '-annuler.sql$' | sort); do psql_ -f "$f"; done
}
annuler() {
  for f in $(ls migrations/*-annuler.sql | sort -r); do psql_ -f "$f"; done
}
base_neuve() {
  psql -q -d postgres -c "drop database if exists $1" -c "create database $1"
  export PGDATABASE=$1
  psql -q -v ON_ERROR_STOP=1 -f tests/shim-supabase.sql
  psql_ -f schema.sql
}

echo "=== Scénario 1 : base neuve"
base_neuve essai_migrations_neuve
installer; installer
psql_ -f tests/essais-organisations.sql
psql_ -f tests/essais-org-signalements.sql
psql_ -f tests/essais-acces-organisations.sql
psql_ -f tests/essais-creation-reservee.sql
psql_ -f tests/essais-membres.sql
psql_ -f tests/essais-territoires.sql
psql_ -f tests/essais-publier.sql
psql_ -f tests/essais-org-annonces.sql
psql_ -f tests/essais-abonnement.sql
psql_ -f tests/essais-ia-lieu.sql
psql_ -f tests/essais-rapport.sql
psql_ -f tests/essais.sql
annuler
test "$(psql -tAc "select count(*) from vigie_migrations")" = "0"
test -z "$(psql -tAc "select to_regclass('public.organizations')")"
psql_ -f schema.sql
installer
psql_ -f tests/essais-organisations.sql
psql_ -f tests/essais-org-signalements.sql
psql_ -f tests/essais-acces-organisations.sql
psql_ -f tests/essais-creation-reservee.sql
psql_ -f tests/essais-membres.sql
psql_ -f tests/essais-territoires.sql
psql_ -f tests/essais-publier.sql
psql_ -f tests/essais-org-annonces.sql
psql_ -f tests/essais-abonnement.sql
psql_ -f tests/essais-ia-lieu.sql
psql_ -f tests/essais-rapport.sql

# Annuler 09 puis 08 seuls : plus de territoires, organisations gardées.
psql_ -f migrations/2026-12-13-17-rapport-territoire-annuler.sql
psql_ -f migrations/2026-12-13-16-ia-lieu-photo-annuler.sql
psql_ -f migrations/2026-12-12-15-abonnement-droits-annuler.sql
psql_ -f migrations/2026-12-08-13-org-annonces-annuler.sql
psql_ -f migrations/2026-12-08-12-annonces-territoire-annuler.sql
psql_ -f migrations/2026-12-08-11-org-publier-annuler.sql
psql_ -f migrations/2026-12-08-09-communes-annuler.sql
test "$(psql -tAc "select count(*) from communes_nc")" = "0"
psql_ -f migrations/2026-12-08-08-territoires-annuler.sql
test -z "$(psql -tAc "select to_regclass('public.communes_nc')")"
test "$(psql -tAc "select count(*) from information_schema.columns where table_name='organizations' and column_name in ('commune_code','province')")" = "0"
test "$(psql -tAc "select count(*) from organizations where slug like 'terr-%'")" -gt 0

# Annuler 06 seul : la création redevient ouverte, comme après 05.
psql_ -f migrations/2026-12-08-06-creation-reservee-annuler.sql
test -z "$(psql -tAc "select to_regclass('public.org_createurs')")"
psql_ <<'SQL'
do $v$
declare u uuid := gen_random_uuid();
begin
  insert into auth.users (id, is_anonymous, email) values (u, false, 'libre@essai.nc');
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform org_creer('annuler-06-essai', 'Libre', 'autre');
  reset role;
  delete from organizations where slug = 'annuler-06-essai';
  delete from auth.users where id = u;
end $v$;
SQL
psql_ -f migrations/2026-12-08-06-creation-reservee.sql
psql_ -f migrations/2026-12-08-08-territoires.sql
for f in migrations/2026-12-08-09-communes-[0-9].sql; do psql_ -f "$f"; done
psql_ -f migrations/2026-12-08-11-org-publier.sql
psql_ -f migrations/2026-12-08-12-annonces-territoire.sql
psql_ -f migrations/2026-12-08-13-org-annonces.sql
# 11 recrée org_publications : relancer 15 pour remettre son garde.
psql_ -f migrations/2026-12-12-15-abonnement-droits.sql
psql_ -f migrations/2026-12-13-16-ia-lieu-photo.sql
psql_ -f migrations/2026-12-13-17-rapport-territoire.sql
psql_ -f tests/essais-creation-reservee.sql
psql_ -f tests/essais-membres.sql
psql_ -f tests/essais-territoires.sql
psql_ -f tests/essais-publier.sql
psql_ -f tests/essais-org-annonces.sql
psql_ -f tests/essais-abonnement.sql
psql_ -f tests/essais-ia-lieu.sql
psql_ -f tests/essais-rapport.sql

echo "=== Scénario 2 : base avec l'ancien système (comme la production)"
base_neuve essai_migrations_ancien
psql_ -f tests/ancien-org-fixture.sql
# Le nouveau script refuse de passer tant que l'ancien système est là.
if psql_ -f migrations/2026-12-08-02-organisations.sql 2>/dev/null; then
  echo "ÉCHEC : 02 accepté alors que l'ancien système est présent"; exit 1
fi
# Son annulation refuse aussi d'effacer les anciennes tables.
if psql_ -f migrations/2026-12-08-02-organisations-annuler.sql 2>/dev/null; then
  echo "ÉCHEC : 02-annuler a accepté de toucher à l'ancien système"; exit 1
fi
installer; installer
psql_ -f tests/essais-reprise-ancien-org.sql
psql_ -f tests/essais-organisations.sql
psql_ -f tests/essais-org-signalements.sql
psql_ -f tests/essais-acces-organisations.sql
psql_ -f tests/essais-creation-reservee.sql
psql_ -f tests/essais-membres.sql
psql_ -f tests/essais-territoires.sql
psql_ -f tests/essais-publier.sql
psql_ -f tests/essais-org-annonces.sql
psql_ -f tests/essais-abonnement.sql
psql_ -f tests/essais-ia-lieu.sql
psql_ -f tests/essais-rapport.sql
psql_ -f tests/essais.sql
annuler
# L'ancien système est revenu à l'identique.
test "$(psql -tAc "select count(*) from public.memberships")" = "4"
test "$(psql -tAc "select count(*) from information_schema.columns where table_schema='public' and table_name='organizations' and column_name='name'")" = "1"
test -n "$(psql -tAc "select to_regprocedure('public.is_org_member(uuid)')")"
test -z "$(psql -tAc "select to_regnamespace('archive_ancien_org')")"
installer
psql_ -f tests/essais-reprise-ancien-org.sql

echo "MIGRATIONS OK (2 scénarios)"
