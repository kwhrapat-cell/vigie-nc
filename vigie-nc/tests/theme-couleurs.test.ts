// Couleurs des deux thèmes : identiques dans lib/theme-couleurs.ts et
// app/globals.css, et lisibles (espace Pro en clair, décision du 10/12/2026).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { contraste } from "../lib/contraste";
import { enTriplet, JETONS, THEME_CLAIR, THEME_SOMBRE, type Jeton } from "../lib/theme-couleurs";

const css = readFileSync(new URL("../app/globals.css", import.meta.url), "utf8");

/** Variables --c-… d'un bloc de globals.css (« :root { » ou « .theme-clair { »). */
function variables(ouverture: string): Record<string, string> {
  const debut = css.indexOf(`\n${ouverture}`);
  assert.ok(debut >= 0, `bloc ${ouverture} introuvable`);
  const bloc = css.slice(debut, css.indexOf("}", debut));
  const v: Record<string, string> = {};
  for (const m of bloc.matchAll(/--c-([a-z0-9-]+):\s*([0-9 ]+);/g)) v[m[1]] = m[2].trim();
  return v;
}

test("globals.css reprend exactement les valeurs de lib/theme-couleurs.ts", () => {
  const sombre = variables(":root {\n  --c-void");
  const clair = variables(".theme-clair {");
  for (const j of JETONS) {
    assert.equal(sombre[j], enTriplet(THEME_SOMBRE[j]), `sombre ${j}`);
    assert.equal(clair[j], enTriplet(THEME_CLAIR[j]), `clair ${j}`);
  }
  assert.equal(Object.keys(sombre).length, JETONS.length);
  assert.equal(Object.keys(clair).length, JETONS.length);
});

test("enTriplet", () => {
  assert.equal(enTriplet("#167F78"), "22 127 120");
  assert.equal(enTriplet("#FFFFFF"), "255 255 255");
});

test("thème clair : tout texte coloré reste lisible sur les fonds (4,5 pour 1)", () => {
  const textes: Jeton[] = ["mist", "mist-dim", "lagoon", "lagoon-dim", "ochre", "danger", "warn", "info", "ok", "rust"];
  for (const fond of ["panel", "panel-2", "void"] as Jeton[]) {
    for (const t of textes) {
      assert.ok(contraste(THEME_CLAIR[t], THEME_CLAIR[fond]) >= 4.5, `${t} sur ${fond}`);
    }
  }
  // Boutons : texte blanc sur primary et sur le rouge des urgences
  for (const fond of ["primary", "primary-strong", "danger", "danger-strong"] as Jeton[]) {
    assert.ok(contraste("#FFFFFF", THEME_CLAIR[fond]) >= 4.5, `blanc sur ${fond}`);
  }
  // Badge « PRO » : texte couleur du fond de page sur le lagon
  assert.ok(contraste(THEME_CLAIR.void, THEME_CLAIR.lagoon) >= 4.5);
});

test("les deux thèmes ont les mêmes jetons", () => {
  assert.deepEqual(Object.keys(THEME_CLAIR).sort(), [...JETONS].sort());
  assert.deepEqual(Object.keys(THEME_SOMBRE).sort(), [...JETONS].sort());
});
