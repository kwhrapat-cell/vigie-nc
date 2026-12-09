import type { Config } from "tailwindcss";
import { couleurVariable, JETONS } from "./lib/theme-couleurs";

// Couleurs reprises des maquettes validées (thème sombre « lagon / terre
// rouge »). Les couleurs des catégories (danger, perturbation, météo) et
// des niveaux de fiabilité sont aussi dans lib/types.ts pour la carte.
const config: Config = {
  content: ["./app/**/*.{ts,tsx}", "./components/**/*.{ts,tsx}", "./lib/**/*.{ts,tsx}"],
  theme: {
    extend: {
      // Ordinateur et tablette en paysage : 960 px au lieu de 1024, pour
      // que la « version pour ordinateur » de Chrome sur téléphone (980 px)
      // et les petites fenêtres montrent aussi la mise en page ordinateur.
      // Même valeur dans les @media de globals.css.
      screens: {
        lg: "960px",
      },
      // Couleurs lues dans des variables CSS (app/globals.css) : sombre
      // partout, clair dans l'espace Pro (classe .theme-clair). Valeurs et
      // rôles dans lib/theme-couleurs.ts.
      colors: Object.fromEntries(JETONS.map((j) => [j, couleurVariable(j)])),
      fontFamily: {
        // Polices servies par le site (next/font, app/layout.tsx)
        display: ["var(--police-titre)", "Space Grotesk", "sans-serif"],
        body: ["var(--police-texte)", "Inter", "sans-serif"],
        mono: ["var(--police-mono)", "IBM Plex Mono", "monospace"],
      },
      keyframes: {
        blink: {
          "0%, 100%": { opacity: "1" },
          "50%": { opacity: "0.25" },
        },
        "fab-in": {
          from: { opacity: "0", transform: "scale(0.5)" },
          to: { opacity: "1", transform: "scale(1)" },
        },
        "pop-in": {
          from: { opacity: "0", transform: "scale(0.6)" },
          to: { opacity: "1", transform: "scale(1)" },
        },
      },
      animation: {
        blink: "blink 1.6s ease-in-out infinite",
        "fab-in": "fab-in 0.5s 0.3s backwards cubic-bezier(.2,.8,.2,1)",
        "pop-in": "pop-in 0.45s cubic-bezier(.2,.8,.2,1) both",
      },
    },
  },
  plugins: [],
};

export default config;
