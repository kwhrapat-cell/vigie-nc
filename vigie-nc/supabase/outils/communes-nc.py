#!/usr/bin/env python3
"""
Vigie NC — fabrique les scripts « limites des communes » (étape 2d).

Source : « Communes de la Nouvelle-Calédonie (limites communales terrestres
simplifiées) », Gouvernement de la Nouvelle-Calédonie, data.gouv.nc,
Licence Ouverte 2.0. Télécharger le GeoJSON :
  https://data.gouv.nc/api/explore/v2.1/catalog/datasets/communes-nc-limites-terrestres-simplifiees/exports/geojson

Usage (Postgres LOCAL avec PostGIS >= 3.4, jamais le vrai projet) :
  python3 -I supabase/outils/communes-nc.py communes.geojson supabase/migrations

Traitement :
  - îlots de moins de 10 ha retirés (aucune route) ;
  - allègement de TOUTES les communes ensemble (ST_CoverageSimplify,
    tolérance 0,0005°) : deux voisines gardent exactement la même frontière ;
  - coordonnées arrondies au 1/10 000e de degré (≈ 11 m), géométries valides ;
  - écrit en TWKB (format compact de PostGIS) encodé en base64, réparti en
    scripts de moins de 20 Ko (limite pratique de l'éditeur SQL Supabase).
Mesuré le 08/12/2026 : écart au tracé d'origine médian 6 m, 95 % < 40 m,
99 % < 120 m ; 38 400 points au lieu de 425 000.
"""
import json
import os
import subprocess
import sys

TOLERANCE = 0.0005
ILOT_MIN_M2 = 100_000
LIMITE_OCTETS = 18_900
PREFIXE = "2026-12-08-09-communes"

# Noms officiels et province de rattachement (Poya : province Nord, où est
# sa mairie ; une petite partie de son territoire est en province Sud).
COMMUNES = {
    "98801": ("Bélep", "nord"), "98802": ("Boulouparis", "sud"), "98803": ("Bourail", "sud"),
    "98804": ("Canala", "nord"), "98805": ("Dumbéa", "sud"), "98806": ("Farino", "sud"),
    "98807": ("Hienghène", "nord"), "98808": ("Houaïlou", "nord"), "98809": ("L'Île-des-Pins", "sud"),
    "98810": ("Kaala-Gomen", "nord"), "98811": ("Koné", "nord"), "98812": ("Koumac", "nord"),
    "98813": ("La Foa", "sud"), "98814": ("Lifou", "iles"), "98815": ("Maré", "iles"),
    "98816": ("Moindou", "sud"), "98817": ("Le Mont-Dore", "sud"), "98818": ("Nouméa", "sud"),
    "98819": ("Ouégoa", "nord"), "98820": ("Ouvéa", "iles"), "98821": ("Païta", "sud"),
    "98822": ("Poindimié", "nord"), "98823": ("Ponérihouen", "nord"), "98824": ("Pouébo", "nord"),
    "98825": ("Pouembout", "nord"), "98826": ("Poum", "nord"), "98827": ("Poya", "nord"),
    "98828": ("Sarraméa", "sud"), "98829": ("Thio", "sud"), "98830": ("Touho", "nord"),
    "98831": ("Voh", "nord"), "98832": ("Yaté", "sud"), "98833": ("Kouaoua", "nord"),
}

BASE = "outil_communes_nc"


def psql(sql, base=BASE):
    r = subprocess.run(["psql", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1", "-d", base],
                       input=sql, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(r.stderr)
    return r.stdout


def lit(v):
    return "'" + str(v).replace("'", "''") + "'"


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    source, sortie = sys.argv[1], sys.argv[2]
    d = json.load(open(source, encoding="utf-8"))
    codes = sorted(f["properties"]["code_com"] for f in d["features"])
    if codes != sorted(COMMUNES):
        sys.exit("Le fichier ne contient pas exactement les 33 communes attendues.")

    psql(f"drop database if exists {BASE}; create database {BASE};", base="postgres")
    lignes = ["create extension postgis;",
              "create table brut(code text primary key, geom geometry(MultiPolygon,4326));"]
    for f in d["features"]:
        lignes.append("insert into brut values (%s, st_multi(st_setsrid(st_geomfromgeojson(%s),4326)));"
                      % (lit(f["properties"]["code_com"]), lit(json.dumps(f["geometry"]))))
    psql("\n".join(lignes))
    res = psql(f"""
      create table simp as
      with parts as (select code, (st_dump(geom)).geom g from brut),
      f as (select code, st_collect(g) g from parts where st_area(g::geography) >= {ILOT_MIN_M2} group by code)
      select code, st_multi(st_reduceprecision(st_setsrid(st_coveragesimplify(g, {TOLERANCE}) over (), 4326), 0.0001)) g from f;
      select count(*) filter (where not st_isvalid(g)) from simp;
      select code || '|' || encode(st_astwkb(g, 4), 'base64') from simp order by code;
    """).split("\n")
    if res[0] != "0":
        sys.exit("Géométries invalides après allègement.")
    blocs = {}
    for ligne in res[1:]:
        if "|" in ligne:
            code, b64 = ligne.split("|", 1)
            blocs[code] = b64
        elif ligne and blocs:
            blocs[code] += ligne  # base64 coupé en lignes par Postgres
    psql(f"drop database {BASE};", base="postgres")

    # Répartition en scripts de moins de 20 Ko : les plus grosses communes
    # d'abord, chacune dans le premier script où elle tient (l'ordre n'a pas
    # d'importance pour la base).
    lots, tailles = [], []
    for code in sorted(blocs, key=lambda c: -len(blocs[c])):
        n = len(blocs[code]) + 200
        for i, t in enumerate(tailles):
            if t + n <= LIMITE_OCTETS:
                lots[i].append(code)
                tailles[i] += n
                break
        else:
            lots.append([code])
            tailles.append(n)
    lots = sorted((sorted(l) for l in lots), key=lambda l: l[0])

    total = len(lots)
    for i, lot in enumerate(lots, 1):
        nom = f"{PREFIXE}-{i}"
        noms = ", ".join(COMMUNES[c][0] for c in lot)
        out = [
            "-- =====================================================================",
            f"-- Vigie NC — LIMITES DES COMMUNES, PARTIE {i}/{total} (étape 2d)",
            f"-- {noms}",
            "-- Source : Gouvernement de la Nouvelle-Calédonie (data.gouv.nc),",
            "-- limites communales terrestres simplifiées, Licence Ouverte 2.0 ;",
            "-- allégées par supabase/outils/communes-nc.py (fichier généré : ne pas",
            "-- modifier à la main). Ré-exécutable. À lancer après 08, dans l'ordre.",
            "-- Résultat attendu : « Success. No rows returned ».",
            "-- Retour arrière : 2026-12-08-09-communes-annuler.sql",
            "-- =====================================================================",
            "",
            "insert into communes_nc (code, nom, province, geom) values",
        ]
        valeurs = []
        for code in lot:
            nomc, prov = COMMUNES[code]
            valeurs.append(f"({lit(code)}, {lit(nomc)}, {lit(prov)}, st_multi(st_setsrid(st_geomfromtwkb(decode(\n'{blocs[code]}', 'base64')), 4326)))")
        out.append(",\n".join(valeurs))
        out.append("on conflict (code) do update set nom = excluded.nom, province = excluded.province,")
        out.append("  geom = excluded.geom, maj_le = now();")
        out.append("")
        if i == total:
            out += [
                "-- L'espace de Païta (créé avant l'étape 2d) est rattaché à sa commune,",
                "-- si aucun autre espace actif ne l'a déjà.",
                "update organizations set commune_code = '98821'",
                " where slug = 'paita' and categorie = 'commune' and statut = 'actif' and commune_code is null",
                "   and not exists (select 1 from organizations o where o.commune_code = '98821' and o.statut = 'actif');",
                "",
            ]
        out.append(f"insert into vigie_migrations (nom) values ({lit(nom)})")
        out.append("on conflict (nom) do nothing;")
        chemin = os.path.join(sortie, nom + ".sql")
        with open(chemin, "w", encoding="utf-8") as fic:
            fic.write("\n".join(out) + "\n")
        print(chemin, os.path.getsize(chemin), "octets :", noms)


if __name__ == "__main__":
    main()
