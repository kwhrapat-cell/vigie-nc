#!/usr/bin/env python3
"""
Vigie NC — fabrique public/limites/communes-nc-v1.json : les contours des
33 communes, allégés pour le téléphone (annonces d'une commune ou d'une
province : le téléphone vérifie lui-même s'il est dedans, sans envoyer sa
position ; lib/contours-communes.ts).

Source : les limites chargées par les scripts 09 (data.gouv.nc, Licence
Ouverte 2.0), lues dans un Postgres LOCAL (PostGIS >= 3.4) où schema.sql
et les migrations ont été installés. Jamais le vrai projet.

Usage :
  PGHOST=… PGDATABASE=… python3 -I supabase/outils/contours-telephone.py public/limites/communes-nc-v1.json

Allègement commun à toutes les communes (ST_CoverageSimplify, 0,002°) et
coordonnées au 1/1000e de degré. Mesuré le 09/12/2026 : écart au tracé
médian 26 m, 95 % < 165 m (le téléphone garde une marge de 300 m) ;
185 Ko, 38 Ko compressé. Changer le contenu = changer le nom (v2…) : le
service worker garde le fichier sans jamais le redemander.
"""
import json
import subprocess
import sys

TOLERANCE = 0.002
SQL = f"""
with s as (select code, province, st_coveragesimplify(geom, {TOLERANCE}) over () g from communes_nc)
select json_build_object(
  'source', 'Limites communales : Gouvernement de la Nouvelle-Calédonie, data.gouv.nc (Licence Ouverte 2.0), allégées',
  'communes', json_agg(json_build_object('code', code, 'province', province,
                       'geo', (st_asgeojson(st_multi(g), 3)::json)->'coordinates') order by code))
from s
"""


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sortie = subprocess.run(["psql", "-tAX", "-v", "ON_ERROR_STOP=1", "-c", SQL],
                            check=True, capture_output=True, text=True).stdout
    donnees = json.loads(sortie)
    if len(donnees.get("communes") or []) != 33:
        sys.exit("33 communes attendues : les scripts 09 sont-ils installés ?")
    with open(sys.argv[1], "w", encoding="utf-8") as f:
        json.dump(donnees, f, ensure_ascii=False, separators=(",", ":"))
    print(sys.argv[1], "écrit")


if __name__ == "__main__":
    main()
