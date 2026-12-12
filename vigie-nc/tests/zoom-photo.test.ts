// Photo d'un signalement en plein écran (lib/zoom-photo.ts) : zoom à deux
// doigts, double toucher, déplacement, sans jamais sortir la photo de l'écran.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  bornerZoom,
  deplacer,
  doubleToucher,
  ecart,
  zoomerAutour,
  ZOOM_DOUBLE_TOUCHER,
  ZOOM_INITIAL,
  ZOOM_MAX,
} from "../lib/zoom-photo";

// Téléphone de 390 × 844 ; photo 4:3 affichée sur toute la largeur.
const ECRAN = { l: 390, h: 844 };
const PHOTO = { l: 390, h: 292.5 };

test("sans zoom, la photo reste centrée et ne bouge pas", () => {
  assert.deepEqual(deplacer(ZOOM_INITIAL, 50, 30), ZOOM_INITIAL);
  assert.deepEqual(bornerZoom({ echelle: 1, x: 80, y: -40 }, PHOTO, ECRAN), ZOOM_INITIAL);
});

test("l'échelle reste entre 1 et ZOOM_MAX", () => {
  assert.equal(bornerZoom({ echelle: 0.4, x: 0, y: 0 }, PHOTO, ECRAN).echelle, 1);
  assert.equal(bornerZoom({ echelle: 9, x: 0, y: 0 }, PHOTO, ECRAN).echelle, ZOOM_MAX);
  assert.equal(zoomerAutour(ZOOM_INITIAL, 20, 0, 0).echelle, ZOOM_MAX);
  assert.equal(zoomerAutour({ echelle: 2, x: 0, y: 0 }, 0.1, 0, 0).echelle, 1);
});

test("le point sous les doigts reste sous les doigts quand on zoome", () => {
  const e = zoomerAutour(ZOOM_INITIAL, 2, 100, 50);
  // Point de la photo qui était en (100, 50) : il est maintenant en x + 100 * 2
  assert.equal(e.echelle, 2);
  assert.equal(e.x + 100 * e.echelle, 100);
  assert.equal(e.y + 50 * e.echelle, 50);
});

test("la photo agrandie ne laisse pas de bande noire sur les côtés", () => {
  // Échelle 2 : photo de 780 px de large → 195 px de marge de chaque côté.
  const b = bornerZoom({ echelle: 2, x: 500, y: 0 }, PHOTO, ECRAN);
  assert.equal(b.x, 195);
  assert.equal(bornerZoom({ echelle: 2, x: -500, y: 0 }, PHOTO, ECRAN).x, -195);
  // Hauteur 585 px < 844 : elle reste centrée en hauteur.
  assert.equal(bornerZoom({ echelle: 2, x: 0, y: 120 }, PHOTO, ECRAN).y, 0);
  // Échelle 4 : 1170 px de haut → 163 px de marge en haut et en bas.
  assert.equal(bornerZoom({ echelle: 4, x: 0, y: 999 }, PHOTO, ECRAN).y, 163);
});

test("double toucher : agrandit autour du point, puis revient à la photo entière", () => {
  const z = doubleToucher(ZOOM_INITIAL, -60, 20);
  assert.equal(z.echelle, ZOOM_DOUBLE_TOUCHER);
  assert.equal(z.x + -60 * z.echelle, -60);
  assert.deepEqual(doubleToucher(z, 0, 0), ZOOM_INITIAL);
});

test("déplacement d'un doigt quand la photo est agrandie", () => {
  assert.deepEqual(deplacer({ echelle: 2, x: 10, y: 0 }, 15, -5), { echelle: 2, x: 25, y: -5 });
});

test("écart entre deux doigts", () => {
  assert.equal(ecart({ x: 0, y: 0 }, { x: 3, y: 4 }), 5);
});
