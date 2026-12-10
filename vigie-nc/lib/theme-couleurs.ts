// Couleurs des jetons Tailwind (`bg-panel`, `text-mist`…), en deux thèmes :
//   - SOMBRE : l'appli publique (maquettes validées « lagon / terre rouge ») ;
//   - CLAIR : l'espace Pro des organisations (/org), décision de Patrice du
//     10/12/2026 (maquettes « B · Administration claire » et « C · Point de
//     situation ») : bureaux éclairés, écrans d'ordinateur, impression.
// tailwind.config.ts lit ces noms ; les VALEURS sont aussi écrites dans
// app/globals.css (`:root` et `.theme-clair`, en triplets « r g b ») :
// tests/theme-couleurs.test.ts vérifie que les deux sont identiques et que
// chaque texte reste lisible (4,5 pour 1 au moins).

export const JETONS = [
  "void",
  "panel",
  "panel-2",
  "line",
  "lagoon",
  "lagoon-dim",
  "primary",
  "primary-strong",
  "rust",
  "rust-bright",
  "ochre",
  "danger",
  "danger-strong",
  "warn",
  "info",
  "ok",
  "mist",
  "mist-dim",
] as const;

export type Jeton = (typeof JETONS)[number];

export const THEME_SOMBRE: Record<Jeton, string> = {
  void: "#081317", // fond de page
  panel: "#0E1C21", // cartes, feuilles
  "panel-2": "#132830", // éléments en relief
  line: "#1E363D", // bordures
  lagoon: "#22B8B0", // accent
  "lagoon-dim": "#7FC9C4",
  primary: "#167F78", // boutons principaux (blanc dessus : 4,8 pour 1, lisible au soleil)
  "primary-strong": "#136B65", // bouton appuyé : un peu plus foncé
  rust: "#C1440E",
  "rust-bright": "#E8622F",
  ochre: "#E8A33D",
  danger: "#E5484D",
  "danger-strong": "#C8343A", // fond des boutons d'urgence (blanc dessus : 5,2 pour 1, lisible au soleil)
  warn: "#F0912E",
  info: "#3B82F6",
  ok: "#2BB673",
  mist: "#EAF6F4", // texte
  "mist-dim": "#93B0AD", // texte secondaire
};

/**
 * Thème clair : mêmes rôles, valeurs inversées. Les couleurs posées en
 * texte sur du blanc sont foncées pour rester à 4,5 pour 1 (le rouge du
 * danger, l'orange, le bleu, l'ocre, le lagon des liens).
 */
export const THEME_CLAIR: Record<Jeton, string> = {
  void: "#F3F6F5",
  panel: "#FFFFFF",
  "panel-2": "#F5F8F7",
  line: "#D3DEDC",
  lagoon: "#0F6B65",
  "lagoon-dim": "#2E7A74",
  primary: "#167F78",
  "primary-strong": "#136B65",
  rust: "#B23D0C",
  "rust-bright": "#C4501F",
  ochre: "#8A5D0A",
  danger: "#C4323A",
  "danger-strong": "#B02A31",
  warn: "#A3530B",
  info: "#2563C9",
  ok: "#1D7A4C",
  mist: "#12201F",
  "mist-dim": "#4E6663",
};

/** « #167F78 » → « 22 127 120 » (format des variables de globals.css). */
export function enTriplet(hex: string): string {
  const h = hex.replace("#", "");
  return [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16)).join(" ");
}

/** Couleur Tailwind lue dans une variable, avec l'opacité (`bg-lagoon/10`). */
export function couleurVariable(jeton: Jeton): string {
  return `rgb(var(--c-${jeton}) / <alpha-value>)`;
}
