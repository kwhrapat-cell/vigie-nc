"use client";

import { useEffect, useState } from "react";

/**
 * Vigilance météo officielle de Météo-France Nouvelle-Calédonie.
 *
 * On affiche la vignette que meteo.nc met à disposition pour être intégrée
 * dans d'autres sites (meteo.nc/fr/widgets-vigilance) : pas de clé, pas de
 * compte, et Météo-France la met à jour toute seule (toutes les 5 minutes).
 * La vignette ne reçoit aucune position, seulement la visite de la page.
 *
 * La météo des téléphones n'est pas utilisable ici : un site web n'a pas
 * accès à l'appli Météo du téléphone, et ce n'est pas la vigilance officielle.
 */
const WIDGET_URL = "https://meteo.nc/fr/widget-vigilance/vigilance";
export const VIGILANCE_PAGE_URL = "https://meteo.nc/fr/vigilance";

export function VigilanceMeteo({ className = "" }: { className?: string }) {
  // Sans réseau, le navigateur afficherait sa page d'erreur (blanche) dans
  // le cadre : on ne charge pas la vignette et on laisse le message.
  const [enLigne, setEnLigne] = useState(true);
  // La vignette est faite pour des pages blanches : fond blanc une fois chargée.
  const [chargee, setChargee] = useState(false);
  useEffect(() => {
    const maj = () => setEnLigne(navigator.onLine);
    maj();
    window.addEventListener("online", maj);
    window.addEventListener("offline", maj);
    return () => {
      window.removeEventListener("online", maj);
      window.removeEventListener("offline", maj);
    };
  }, []);

  return (
    <section
      className={`rounded-xl border border-line bg-panel px-3 pb-3 ${className}`}
      aria-labelledby="vigilance-titre"
    >
      {/* Le lien vers meteo.nc est dans l'en-tête : la vignette prend moins
          de place (écran Alertes, carte sur ordinateur). */}
      <div className="flex items-center justify-between gap-2">
        <div className="min-w-0 py-1.5">
          <h2 id="vigilance-titre" className="font-display font-semibold text-[15.5px] leading-tight">
            Vigilance météo
          </h2>
          <p className="text-[12.5px] text-mist-dim">Source : Météo-France</p>
        </div>
        <a
          href={VIGILANCE_PAGE_URL}
          target="_blank"
          rel="noopener noreferrer"
          aria-label="Détail par phénomène et conseils sur meteo.nc (ouvre le site de Météo-France)"
          className="flex min-h-[44px] shrink-0 items-center gap-1.5 text-[14px] font-medium text-lagoon"
        >
          Détail et conseils
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} className="w-4 h-4 shrink-0" aria-hidden>
            <path d="M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </a>
      </div>

      <div className="flex justify-center">
        {/* Pas de fond blanc : si la vignette ne charge pas (pas de réseau),
            on voit le message ci-dessous au lieu d'un rectangle blanc vide.
            Le fond blanc n'arrive qu'une fois la vignette chargée. */}
        <div className="relative w-[302px] max-w-full h-[122px] overflow-hidden rounded-lg bg-panel-2">
          <p className="absolute inset-0 flex items-center justify-center px-4 text-center text-[13px] text-mist-dim">
            {enLigne ? "Chargement de la vigilance…" : "Pas de réseau : vigilance indisponible pour l'instant."}
          </p>
          {enLigne && (
            <iframe
              src={WIDGET_URL}
              title="Vigilance météo de Météo-France Nouvelle-Calédonie"
              width={302}
              height={122}
              loading="lazy"
              referrerPolicy="no-referrer"
              // La vignette a besoin de ses scripts ; elle ne peut pas faire
              // quitter l'appli (pas de navigation de la page principale).
              sandbox="allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox"
              onLoad={() => setChargee(true)}
              className={`relative block w-full h-full border-0 ${chargee ? "bg-white" : ""}`}
            />
          )}
        </div>
      </div>
    </section>
  );
}
