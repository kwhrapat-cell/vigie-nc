// Photo d'un signalement en plein écran (components/PhotoPleinEcran.tsx) :
// zoom à deux doigts, double toucher, déplacement de la photo agrandie.
//
// Logique pure, testée par tests/zoom-photo.test.ts. Les positions sont
// comptées depuis le CENTRE de l'écran de la photo (le composant applique
// `translate(x, y) scale(echelle)` avec l'origine au centre).

export interface EtatZoom {
  echelle: number;
  x: number;
  y: number;
}

export interface Taille {
  l: number; // largeur
  h: number; // hauteur
}

/** Photo entière à l'écran, sans zoom. */
export const ZOOM_INITIAL: EtatZoom = { echelle: 1, x: 0, y: 0 };

/** Au-delà, la photo (réduite sur le téléphone avant envoi) devient floue. */
export const ZOOM_MAX = 4;

/** Zoom donné par un double toucher. */
export const ZOOM_DOUBLE_TOUCHER = 2.5;

/** Deux touchers à moins de ce délai = double toucher. */
export const DOUBLE_TOUCHER_MS = 300;

/** Un doigt qui bouge de moins de ça (en px) = un toucher, pas un glissement. */
export const TOUCHER_TOLERANCE_PX = 10;

/**
 * Garde l'échelle entre 1 et ZOOM_MAX et empêche la photo agrandie de
 * sortir de l'écran (pas de bande noire d'un côté quand on la déplace).
 * `photo` = taille de la photo affichée sans zoom, `ecran` = taille de la zone.
 */
export function bornerZoom(e: EtatZoom, photo: Taille, ecran: Taille): EtatZoom {
  const echelle = Math.min(ZOOM_MAX, Math.max(1, e.echelle));
  if (echelle === 1) return ZOOM_INITIAL;
  const maxX = Math.max(0, (photo.l * echelle - ecran.l) / 2);
  const maxY = Math.max(0, (photo.h * echelle - ecran.h) / 2);
  return {
    echelle,
    x: Math.min(maxX, Math.max(-maxX, e.x)),
    y: Math.min(maxY, Math.max(-maxY, e.y)),
  };
}

/**
 * Zoom de `facteur` autour du point (px, py) (depuis le centre) : ce point
 * de la photo reste sous les doigts. Pas de bornes ici (appeler bornerZoom).
 */
export function zoomerAutour(e: EtatZoom, facteur: number, px: number, py: number): EtatZoom {
  const echelle = Math.min(ZOOM_MAX, Math.max(1, e.echelle * facteur));
  const r = echelle / e.echelle;
  return {
    echelle,
    x: px - (px - e.x) * r,
    y: py - (py - e.y) * r,
  };
}

/** Double toucher : agrandit autour du point touché, ou revient à la photo entière. */
export function doubleToucher(e: EtatZoom, px: number, py: number): EtatZoom {
  if (e.echelle > 1.05) return ZOOM_INITIAL;
  return zoomerAutour(ZOOM_INITIAL, ZOOM_DOUBLE_TOUCHER, px, py);
}

/** Déplacement d'un doigt (seulement si la photo est agrandie). */
export function deplacer(e: EtatZoom, dx: number, dy: number): EtatZoom {
  if (e.echelle <= 1) return e;
  return { ...e, x: e.x + dx, y: e.y + dy };
}

/** Pincement : écart entre deux doigts. */
export function ecart(a: { x: number; y: number }, b: { x: number; y: number }): number {
  return Math.hypot(a.x - b.x, a.y - b.y);
}
