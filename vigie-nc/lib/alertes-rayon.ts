// Distances des alertes sur le téléphone (étape 3a : 1 km ajouté, décision
// de Patrice du 08/12/2026). Logique pure, testée par tests/alertes-rayon.test.ts.

export type AlertRadiusKm = 1 | 3 | 5 | 10;
export const ALERT_RADII_KM: AlertRadiusKm[] = [1, 3, 5, 10];

/**
 * Lieu tel que la base le garde : arrondi à ~1 km (2 décimales), ou à
 * ~100 m (3 décimales) pour un rayon de 1 km. Même règle que notif_abonner.
 */
export function arrondiAlerte(valeur: number, rayonKm: AlertRadiusKm): number {
  const f = rayonKm === 1 ? 1000 : 100;
  return Math.round(valeur * f) / f;
}
