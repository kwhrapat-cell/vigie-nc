// Alertes à 1, 3, 5 ou 10 km (étape 3a) : même arrondi que la base (notif_abonner).
import { test } from "node:test";
import assert from "node:assert/strict";
import { ALERT_RADII_KM, arrondiAlerte } from "../lib/alertes-rayon";

test("alertes : quatre distances, 1 km compris", () => {
  assert.deepEqual(ALERT_RADII_KM, [1, 3, 5, 10]);
});

test("alertes : lieu arrondi à ~100 m pour 1 km, ~1 km sinon", () => {
  assert.equal(arrondiAlerte(-22.27654, 1), -22.277);
  assert.equal(arrondiAlerte(166.45678, 1), 166.457);
  for (const km of [3, 5, 10] as const) {
    assert.equal(arrondiAlerte(-22.27654, km), -22.28);
    assert.equal(arrondiAlerte(166.45678, km), 166.46);
  }
});
