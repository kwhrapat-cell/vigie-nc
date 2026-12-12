"use client";

import { useCallback, useEffect, useRef, useState, type PointerEvent as PointerEventReact } from "react";
import { createPortal } from "react-dom";
import { useRetourFerme } from "@/lib/useRetourFerme";
import {
  bornerZoom,
  deplacer,
  doubleToucher,
  ecart,
  zoomerAutour,
  DOUBLE_TOUCHER_MS,
  TOUCHER_TOLERANCE_PX,
  ZOOM_INITIAL,
  type EtatZoom,
} from "@/lib/zoom-photo";

// Photo d'un signalement (décision de Patrice du 13/12/2026 : « dès que tu
// cliques sur l'incident, tu vois la photo en grand ») :
// - PhotoFiche : dans la fiche, la photo ENTIÈRE (plus recadrée), bouton
//   « Agrandir » ; la toucher ouvre le plein écran ;
// - PhotoPleinEcran : fond noir, zoom à deux doigts, double toucher,
//   molette sur ordinateur, déplacement de la photo agrandie
//   (lib/zoom-photo.ts) ; fermée par la croix, Échap, le bouton Retour du
//   téléphone (useRetourFerme) ou un toucher à côté de la photo.
// La même adresse d'image que la fiche : rien de plus n'est téléchargé.

type EtatImage = "chargement" | "pret" | "erreur";

interface PhotoFicheProps {
  src: string;
  alt: string;
  /** Ligne du haut du plein écran (type du signalement). */
  titre: string;
  /** Ligne sous le titre (lieu, heure). */
  sousTitre?: string;
}

function IconeAgrandir({ taille = 18 }: { taille?: number }) {
  return (
    <svg width={taille} height={taille} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M14 4h6v6M10 20H4v-6M20 4l-7 7M4 20l7-7" />
    </svg>
  );
}

/** Photo dans la fiche du signalement. À monter avec key={src}. */
export function PhotoFiche({ src, alt, titre, sousTitre }: PhotoFicheProps) {
  const [etat, setEtat] = useState<EtatImage>("chargement");
  const [ouverte, setOuverte] = useState(false);
  const boutonRef = useRef<HTMLButtonElement>(null);
  const imgRef = useRef<HTMLImageElement>(null);

  // Image déjà en cache (fiche rouverte) : « load » a pu passer avant nous.
  useEffect(() => {
    const img = imgRef.current;
    if (img?.complete) setEtat(img.naturalWidth > 0 ? "pret" : "erreur");
  }, []);

  const fermer = useCallback(() => {
    setOuverte(false);
    // Le clavier revient sur la photo, pas en haut de la page.
    requestAnimationFrame(() => boutonRef.current?.focus({ preventScroll: true }));
  }, []);

  if (etat === "erreur") {
    return (
      <p className="mt-3 rounded-xl border border-line bg-panel-2 px-3 py-2.5 text-[14px] text-mist-dim">
        La photo n&apos;a pas pu s&apos;afficher (connexion ?). Le reste du signalement est à jour.
      </p>
    );
  }

  return (
    <figure className="mt-3">
      <button
        ref={boutonRef}
        type="button"
        onClick={() => setOuverte(true)}
        aria-label="Agrandir la photo"
        className="relative block w-full overflow-hidden rounded-xl border border-line bg-black"
      >
        {etat === "chargement" && (
          <span className="absolute inset-0 flex items-center justify-center text-[14px] text-mist-dim">
            Chargement de la photo…
          </span>
        )}
        {/* eslint-disable-next-line @next/next/no-img-element */}
        <img
          ref={imgRef}
          src={src}
          alt={alt}
          onLoad={() => setEtat("pret")}
          onError={() => setEtat("erreur")}
          className={`mx-auto block h-auto w-auto max-w-full max-h-[45dvh] ${etat === "pret" ? "" : "min-h-[200px] opacity-0"}`}
        />
        {etat === "pret" && (
          <span className="absolute right-2.5 bottom-2.5 flex min-h-[44px] items-center gap-2 rounded-full bg-void/80 px-3.5 text-[14px] font-semibold text-mist">
            <IconeAgrandir />
            Agrandir
          </span>
        )}
      </button>
      <figcaption className="mt-1.5 text-[12px] text-mist-dim">
        Touche la photo pour la voir en grand · visages floutés automatiquement (il peut en manquer : signale-le ci-dessous)
      </figcaption>
      {ouverte && <PhotoPleinEcran src={src} alt={alt} titre={titre} sousTitre={sousTitre} onClose={fermer} />}
    </figure>
  );
}

interface PleinEcranProps extends PhotoFicheProps {
  onClose: () => void;
}

interface Point {
  x: number;
  y: number;
}

/** Photo en plein écran, par-dessus tout (portail dans <body>). */
export function PhotoPleinEcran({ src, alt, titre, sousTitre, onClose }: PleinEcranProps) {
  useRetourFerme(true, onClose);

  const zoneRef = useRef<HTMLDivElement>(null);
  const imgRef = useRef<HTMLImageElement>(null);
  const fermerRef = useRef<HTMLButtonElement>(null);
  const [zoom, setZoom] = useState<EtatZoom>(ZOOM_INITIAL);
  const [etat, setEtat] = useState<EtatImage>("chargement");
  // Pendant un geste, la photo suit le doigt sans animation.
  const [geste, setGeste] = useState(false);
  const [monte, setMonte] = useState(false);

  const doigts = useRef(new Map<number, Point>());
  const pince = useRef<{ ecart: number; milieu: Point } | null>(null);
  const toucher = useRef<{ debut: Point; t: number; bouge: boolean; surPhoto: boolean } | null>(null);
  const dernierToucher = useRef<{ p: Point; t: number } | null>(null);
  // Fermer au « clic » qui suit le toucher, pas avant : fermée trop tôt, le
  // clic du doigt retombait sur la photo de la fiche et la rouvrait.
  const fermerAuClic = useRef(false);

  useEffect(() => setMonte(true), []);

  /** Garde la photo dans l'écran (lib/zoom-photo.ts). */
  const borner = useCallback((z: EtatZoom): EtatZoom => {
    const img = imgRef.current;
    const zone = zoneRef.current;
    if (!img || !zone) return ZOOM_INITIAL;
    return bornerZoom(z, { l: img.offsetWidth, h: img.offsetHeight }, { l: zone.clientWidth, h: zone.clientHeight });
  }, []);

  // Position depuis le centre de la zone.
  const depuisCentre = (e: { clientX: number; clientY: number }): Point => {
    const r = zoneRef.current?.getBoundingClientRect();
    if (!r) return { x: 0, y: 0 };
    return { x: e.clientX - r.left - r.width / 2, y: e.clientY - r.top - r.height / 2 };
  };

  // Échap ferme la photo SEULEMENT (pas la fiche dessous, qui écoute aussi
  // Échap) : écouteur en phase de capture, qui arrête l'événement.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      e.stopPropagation();
      onClose();
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [onClose]);

  // Le clavier va sur la croix ; le téléphone tourné : photo entière.
  useEffect(() => {
    if (!monte) return;
    fermerRef.current?.focus({ preventScroll: true });
    const surTaille = () => setZoom(ZOOM_INITIAL);
    window.addEventListener("resize", surTaille);
    return () => window.removeEventListener("resize", surTaille);
  }, [monte]);

  // Molette (ordinateur) : écouteur « non passif » pour empêcher la page de défiler.
  useEffect(() => {
    const zone = zoneRef.current;
    if (!zone) return;
    const onWheel = (e: WheelEvent) => {
      e.preventDefault();
      const p = depuisCentre(e);
      const facteur = Math.exp(-e.deltaY * 0.0015);
      setZoom((z) => borner(zoomerAutour(z, facteur, p.x, p.y)));
    };
    zone.addEventListener("wheel", onWheel, { passive: false });
    return () => zone.removeEventListener("wheel", onWheel);
  }, [monte, borner]);

  // Image déjà en cache : « load » a pu passer avant nous.
  useEffect(() => {
    const img = imgRef.current;
    if (img?.complete) setEtat(img.naturalWidth > 0 ? "pret" : "erreur");
  }, [monte]);

  function onPointerDown(e: PointerEventReact<HTMLDivElement>) {
    if (e.pointerType === "mouse" && e.button !== 0) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    fermerAuClic.current = false;
    const p = depuisCentre(e);
    doigts.current.set(e.pointerId, p);
    setGeste(true);
    if (doigts.current.size === 1) {
      toucher.current = { debut: p, t: e.timeStamp, bouge: false, surPhoto: e.target === imgRef.current };
    } else if (doigts.current.size === 2) {
      const [a, b] = [...doigts.current.values()];
      pince.current = { ecart: ecart(a, b), milieu: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 } };
      toucher.current = null; // deux doigts : ce n'est pas un toucher
    }
  }

  function onPointerMove(e: PointerEventReact<HTMLDivElement>) {
    const avant = doigts.current.get(e.pointerId);
    if (!avant) return;
    const p = depuisCentre(e);
    doigts.current.set(e.pointerId, p);

    if (doigts.current.size >= 2 && pince.current) {
      const [a, b] = [...doigts.current.values()];
      const d = ecart(a, b);
      const milieu = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 };
      const { ecart: d0, milieu: m0 } = pince.current;
      const facteur = d0 > 0 ? d / d0 : 1;
      setZoom((z) => borner(deplacer(zoomerAutour(z, facteur, milieu.x, milieu.y), milieu.x - m0.x, milieu.y - m0.y)));
      pince.current = { ecart: d, milieu };
      return;
    }

    const t = toucher.current;
    if (t && Math.hypot(p.x - t.debut.x, p.y - t.debut.y) > TOUCHER_TOLERANCE_PX) t.bouge = true;
    setZoom((z) => borner(deplacer(z, p.x - avant.x, p.y - avant.y)));
  }

  function finDoigt(e: PointerEventReact<HTMLDivElement>, annule: boolean) {
    if (!doigts.current.delete(e.pointerId)) return;
    if (doigts.current.size === 1) {
      // Fin du pincement : le doigt qui reste continue de déplacer la photo.
      pince.current = null;
      return;
    }
    if (doigts.current.size > 0) return;
    setGeste(false);
    setZoom((z) => borner(z));

    const t = toucher.current;
    toucher.current = null;
    if (annule || !t || t.bouge) return;
    const p = depuisCentre(e);
    const d = dernierToucher.current;
    if (d && e.timeStamp - d.t < DOUBLE_TOUCHER_MS && Math.hypot(p.x - d.p.x, p.y - d.p.y) < 40) {
      dernierToucher.current = null;
      setZoom((z) => borner(doubleToucher(z, p.x, p.y)));
      return;
    }
    dernierToucher.current = { p, t: e.timeStamp };
    // Toucher à côté de la photo, sans zoom : on ferme (au clic, juste après).
    fermerAuClic.current = !t.surPhoto && zoom.echelle <= 1;
  }

  if (!monte) return null;

  const agrandie = zoom.echelle > 1.01;

  return createPortal(
    <div
      role="dialog"
      aria-modal="true"
      aria-label={`Photo du signalement : ${titre}`}
      className="fixed inset-0 z-[80] bg-black text-white select-none"
    >
      <div
        ref={zoneRef}
        className="absolute inset-0 flex items-center justify-center overflow-hidden"
        style={{ touchAction: "none" }}
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={(e) => finDoigt(e, false)}
        onPointerCancel={(e) => finDoigt(e, true)}
        onClick={() => {
          if (!fermerAuClic.current) return;
          fermerAuClic.current = false;
          onClose();
        }}
      >
        {etat === "chargement" && <p className="absolute text-[15px] text-white/75">Chargement de la photo…</p>}
        {etat === "erreur" ? (
          <p className="px-6 text-center text-[15px] text-white/80">La photo n&apos;a pas pu s&apos;afficher. Vérifie ta connexion.</p>
        ) : (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            ref={imgRef}
            src={src}
            alt={alt}
            draggable={false}
            onLoad={() => setEtat("pret")}
            onError={() => setEtat("erreur")}
            className={`block max-h-full max-w-full ${etat === "pret" ? "" : "opacity-0"}`}
            style={{
              transform: `translate3d(${zoom.x}px, ${zoom.y}px, 0) scale(${zoom.echelle})`,
              transformOrigin: "center",
              transition: geste ? "none" : "transform 0.2s ease-out",
              willChange: "transform",
            }}
          />
        )}
      </div>

      {/* Barres du haut et du bas : seuls les boutons captent le doigt. */}
      <div
        className="pointer-events-none absolute inset-x-0 top-0 flex items-start justify-between gap-3 bg-gradient-to-b from-black/85 to-transparent pb-7 pl-4 pr-3"
        style={{ paddingTop: "calc(1rem + env(safe-area-inset-top))" }}
      >
        <div className="min-w-0 pt-1">
          <p className="text-[16px] font-semibold leading-tight">{titre}</p>
          {sousTitre && <p className="mt-0.5 text-[14px] text-white/75">{sousTitre}</p>}
        </div>
        <button
          ref={fermerRef}
          type="button"
          onClick={onClose}
          aria-label="Fermer la photo"
          className="pointer-events-auto flex h-12 w-12 shrink-0 items-center justify-center rounded-full bg-white/15 text-[22px]"
        >
          ✕
        </button>
      </div>

      <div
        className="pointer-events-none absolute inset-x-0 bottom-0 flex flex-col items-center gap-2 bg-gradient-to-t from-black/85 to-transparent px-5 pt-10 text-center"
        style={{ paddingBottom: "calc(1.5rem + env(safe-area-inset-bottom))" }}
      >
        {agrandie ? (
          <>
            <button
              type="button"
              onClick={() => setZoom(ZOOM_INITIAL)}
              className="pointer-events-auto flex min-h-[48px] items-center gap-2 rounded-full bg-white/20 px-5 text-[15px] font-semibold"
            >
              Revenir à la photo entière
            </button>
            <p className="text-[13px] text-white/70">Glisse avec un doigt pour te déplacer dans la photo</p>
          </>
        ) : (
          etat === "pret" && (
            <>
              <p className="rounded-full bg-white/10 px-4 py-2.5 text-[14px]">
                Pince avec deux doigts ou touche deux fois pour zoomer
              </p>
              <p className="text-[12px] text-white/65">Visages floutés automatiquement (il peut en manquer : signale-le depuis la fiche)</p>
            </>
          )
        )}
      </div>
    </div>,
    document.body,
  );
}
