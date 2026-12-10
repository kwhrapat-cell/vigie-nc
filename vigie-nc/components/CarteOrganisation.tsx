"use client";

import { useEffect, useRef, useState } from "react";
import type * as Leaflet from "leaflet";
import { poserFond } from "@/lib/fond-carte";
import { NC_BOUNDS } from "@/lib/map-styles";
import type { SourceCarte } from "@/lib/org";
import { readMapStyle } from "@/lib/preferences";
import { emprise, type MultiPolygone } from "@/lib/territoire";
import { couleurSur } from "@/lib/contraste";
import { REPORT_TYPE_HEX, type ReportType } from "@/lib/types";

/** Un point de la carte du tableau de bord, quelle que soit sa source. */
export interface PointCarte {
  id: string;
  source: SourceCarte;
  type: ReportType;
  lat: number;
  lng: number;
}

/**
 * Forme de chaque source (la couleur reste celle du type, comme sur la
 * carte publique) : rond = citoyen ; rond cerclé d'or = officiel
 * « Vérifié » ; losange cerclé de blanc = privé. Mêmes formes dans la
 * légende (FormeSource).
 */
export function htmlForme(source: SourceCarte, couleur: string, taille = 1): string {
  const t = (n: number) => Math.round(n * taille);
  if (source === "prive") {
    return `<span style="display:block;width:${t(15)}px;height:${t(15)}px;margin:${t(4)}px;transform:rotate(45deg);background:${couleur};border:2px solid #fff;box-shadow:0 0 0 1.5px #081317"></span>`;
  }
  if (source === "officiel") {
    return `<span style="display:block;width:${t(17)}px;height:${t(17)}px;margin:${t(3)}px;border-radius:50%;background:${couleur};border:3px solid #E8A33D;box-shadow:0 0 0 1.5px #081317"></span>`;
  }
  return `<span style="display:block;width:${t(13)}px;height:${t(13)}px;margin:${t(5)}px;border-radius:50%;background:${couleur};border:2px solid #081317"></span>`;
}

/**
 * Repère numéroté du point de situation (maquette « C ») : rond de la
 * couleur de la catégorie, numéro lisible dessus ; anneau lagon = vérifié
 * par une source officielle. Seul le numéro est écrit : aucun texte saisi.
 */
export function htmlNumero(n: number, couleur: string, verifie: boolean, choisi = false): string {
  const t = choisi ? 32 : 26;
  const anneau = verifie ? "0 0 0 3px #167F78," : "";
  return `<span style="display:flex;align-items:center;justify-content:center;width:${t}px;height:${t}px;margin:${(44 - t) / 2}px;border-radius:50%;background:${couleur};color:${couleurSur(couleur)};border:2.5px solid #fff;box-shadow:${anneau}0 2px 6px rgba(16,40,38,.4);font:700 ${choisi ? 15 : 13}px/1 var(--police-texte),Inter,sans-serif;box-sizing:border-box">${Math.max(0, Math.floor(n))}</span>`;
}

/** La même forme, en React, pour la légende et les listes. */
export function FormeSource({ source, couleur = "#7FC9C4" }: { source: SourceCarte; couleur?: string }) {
  return <span aria-hidden className="inline-block shrink-0" dangerouslySetInnerHTML={{ __html: htmlForme(source, couleur, 0.9) }} />;
}

/**
 * Carte du tableau de bord d'une organisation : les trois sources
 * superposées, chacune affichable ou non. Toucher un point le sélectionne
 * (le détail s'affiche sous la carte, en React : aucun texte saisi par
 * quelqu'un n'est mis dans la carte). `contour` : territoire officiel de
 * l'organisation (étape 2d) : tracé, et la carte s'y cadre ; null : aucun ;
 * undefined : encore en chargement (le cadrage attend). `numeros` : repères
 * numérotés (point de situation), dans l'ordre de la liste. `lignes` : tracés
 * des lignes d'un transporteur (démo SMTI), sous les points ; la carte s'y
 * cadre, puis sur `ligneCadree` quand elle change.
 */
export function CarteOrganisation({
  points,
  visibles,
  selection,
  onSelection,
  contour,
  numeros,
  lignes,
  ligneCadree,
}: {
  contour?: MultiPolygone | null;
  numeros?: Record<string, number>;
  lignes?: { id: string; points: [number, number][]; couleur: string; attenue?: boolean }[];
  ligneCadree?: string | null;
  points: PointCarte[];
  visibles: Record<SourceCarte, boolean>;
  selection: string | null;
  onSelection: (p: PointCarte | null) => void;
}) {
  const conteneur = useRef<HTMLDivElement>(null);
  const leaflet = useRef<typeof Leaflet | null>(null);
  const carte = useRef<Leaflet.Map | null>(null);
  const couche = useRef<Leaflet.LayerGroup | null>(null);
  const coucheContour = useRef<Leaflet.Polygon | null>(null);
  const coucheLignes = useRef<Leaflet.LayerGroup | null>(null);
  const debrancher = useRef<(() => void) | null>(null);
  const cadreFait = useRef(false);
  const [prete, setPrete] = useState(false);
  const onSelectionRef = useRef(onSelection);
  onSelectionRef.current = onSelection;

  useEffect(() => {
    let annule = false;
    let minuterie: ReturnType<typeof setTimeout> | undefined;
    (async () => {
      const mod = await import("leaflet");
      const L = ((mod as unknown as { default?: typeof Leaflet }).default ?? mod) as typeof Leaflet;
      if (annule || !conteneur.current || carte.current) return;
      const map = L.map(conteneur.current, { zoomControl: false, minZoom: 6 });
      if (window.matchMedia?.("(hover: hover) and (pointer: fine)").matches) {
        L.control.zoom({ position: "bottomright", zoomInTitle: "Zoomer", zoomOutTitle: "Dézoomer" }).addTo(map);
      }
      map.fitBounds(NC_BOUNDS, { padding: [8, 8] });
      debrancher.current = poserFond(L, map, conteneur.current, readMapStyle());
      map.on("click", () => onSelectionRef.current(null));
      couche.current = L.layerGroup().addTo(map);
      leaflet.current = L;
      carte.current = map;
      setPrete(true);
      // Après la mise en page ; jamais sur une carte déjà retirée (onglet quitté).
      minuterie = setTimeout(() => {
        if (carte.current === map) map.invalidateSize();
      }, 200);
    })();
    return () => {
      annule = true;
      clearTimeout(minuterie);
      carte.current?.stop();
      debrancher.current?.();
      debrancher.current = null;
      carte.current?.remove();
      carte.current = null;
      couche.current = null;
      coucheContour.current = null;
      cadreFait.current = false;
      setPrete(false);
    };
  }, []);

  useEffect(() => {
    const L = leaflet.current;
    const map = carte.current;
    const groupe = couche.current;
    if (!prete || !L || !map || !groupe) return;
    groupe.clearLayers();
    // Les privés par-dessus, puis les officiels, puis les citoyens.
    const ordre: Record<SourceCarte, number> = { citoyen: 0, officiel: 1, prive: 2 };
    const affiches = points.filter((p) => visibles[p.source]).sort((a, b) => ordre[a.source] - ordre[b.source]);
    for (const p of affiches) {
      const choisi = p.id === selection;
      const couleur = REPORT_TYPE_HEX[p.type] ?? "#7FC9C4";
      const numero = numeros?.[p.id];
      const html =
        numero !== undefined
          ? htmlNumero(numero, couleur, p.source === "officiel", choisi)
          : htmlForme(p.source, couleur, choisi ? 1.35 : 1);
      // Zone à toucher de 44 px au moins, repère centré dedans (revue de design du 09/12/2026).
      const taille = 44;
      L.marker([p.lat, p.lng], {
        icon: L.divIcon({ className: "vigie-cible", html, iconSize: [taille, taille], iconAnchor: [taille / 2, taille / 2] }),
        keyboard: true,
        zIndexOffset: choisi ? 1000 : numero !== undefined ? 500 - numero : ordre[p.source] * 100,
      })
        .on("click", (e: Leaflet.LeafletMouseEvent) => {
          L.DomEvent.stopPropagation(e);
          onSelectionRef.current(p);
        })
        .addTo(groupe);
    }
    // Au premier affichage, sans territoire : cadrer sur les points privés s'il y en a.
    if (!cadreFait.current && contour === null && !lignes?.length && points.length > 0) {
      const prives = points.filter((p) => p.source === "prive");
      if (prives.length > 0) {
        map.fitBounds(L.latLngBounds(prives.map((p) => [p.lat, p.lng] as [number, number])), {
          padding: [40, 40],
          maxZoom: 12,
          animate: false,
        });
      }
      cadreFait.current = true;
    }
  }, [prete, points, visibles, selection, contour, numeros, lignes]);

  // Lignes d'un transporteur, sous les points ; cadrage sur toutes, puis sur celle choisie.
  const cleLignes = (lignes ?? []).map((l) => `${l.id}:${l.attenue ? 0 : 1}`).join(",");
  useEffect(() => {
    const L = leaflet.current;
    const map = carte.current;
    if (!prete || !L || !map) return;
    coucheLignes.current?.remove();
    coucheLignes.current = null;
    if (!lignes?.length) return;
    const groupe = L.layerGroup().addTo(map);
    coucheLignes.current = groupe;
    for (const l of lignes) {
      // Liseré blanc dessous : le tracé reste lisible sur toutes les routes du fond.
      L.polyline(l.points, { color: "#ffffff", weight: 8, opacity: l.attenue ? 0.4 : 0.9, interactive: false }).addTo(groupe);
      L.polyline(l.points, { color: l.couleur, weight: 4.5, opacity: l.attenue ? 0.35 : 0.9, interactive: false }).addTo(groupe);
    }
    const cible = lignes.find((l) => l.id === ligneCadree);
    const tous = (cible ? [cible] : lignes).flatMap((l) => l.points);
    if (tous.length > 1) map.fitBounds(L.latLngBounds(tous), { padding: [24, 24], animate: cadreFait.current });
    cadreFait.current = true;
    // eslint-disable-next-line react-hooks/exhaustive-deps -- redessiné quand les lignes ou leur état changent
  }, [prete, cleLignes, ligneCadree]);

  // Contour du territoire, sous les points ; la carte s'y cadre une fois.
  useEffect(() => {
    const L = leaflet.current;
    const map = carte.current;
    if (!prete || !L || !map) return;
    coucheContour.current?.remove();
    coucheContour.current = null;
    if (!contour || contour.length === 0) return;
    const anneaux = contour.map((poly) => poly.map((anneau) => anneau.map(([lng, lat]) => [lat, lng] as [number, number])));
    coucheContour.current = L.polygon(anneaux, {
      color: "#7FC9C4",
      weight: 2.5,
      opacity: 0.9,
      fillColor: "#7FC9C4",
      fillOpacity: 0.05,
      interactive: false,
    }).addTo(map);
    coucheContour.current.bringToBack();
    if (!cadreFait.current) {
      map.fitBounds(emprise(contour), { padding: [16, 16], animate: false });
      cadreFait.current = true;
    }
  }, [prete, contour]);

  return <div ref={conteneur} className="absolute inset-0 isolate" aria-label="Carte de l'organisation" />;
}
