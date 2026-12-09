"use client";

import Link from "next/link";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { LiveMap } from "./LiveMap";
import { HomeSheet } from "./HomeSheet";
import { ReportDetail } from "./ReportDetail";
import { BottomNav, NavOrdi } from "./BottomNav";
import { BandeauPanneauReplie } from "./BandeauPanneauReplie";
import { VigilanceMeteo } from "./VigilanceMeteo";
import { WelcomeNotice } from "./WelcomeNotice";
import { AnnonceBanner } from "./AnnonceBanner";
import { TravauxBanner } from "./TravauxBanner";
import { ImpactBanner } from "./ImpactBanner";
import { InvitationTrajet, TrajetResume } from "./TrajetResume";
import { AidePosition } from "./AidePosition";
import { AstuceCarte, BoutonLegende, LegendeCarte } from "./LegendeCarte";
import { PIN_ZONE_SVG } from "./LiveMap";
import { AUCUN_BANDEAU, Bandeau, bandeauAffiche, masquePar, Presences } from "@/lib/bandeaux";
import { avatarSvg } from "@/lib/avatar";
import { useNiveau } from "@/lib/useNiveau";
import { DemandeConfirmation } from "./DemandeConfirmation";
import { BandeauConduite, BarreConduite, BoutonConduite, useModeConduite } from "./ModeConduite";
import { Logo } from "./ui";
import { PleinEcranButton, RecenterButton, ZoneSelector } from "./MapControls";
import { CONDUITE_RECENTRAGE_MS } from "@/lib/conduite";
import { isSupabaseConfigured } from "@/lib/supabase";
import { useDemo } from "@/lib/useDemo";
import { distanceM, LatLng } from "@/lib/geo";
import {
  dansLaCaledonie,
  DEFAULT_MAP_STYLE,
  effacerPointZone,
  estOrdiSouris,
  MapStyle,
  readMapStyle,
  readPanneauReplie,
  readPointZone,
  readRadiusKm,
  readZoneChoice,
  savePanneauReplie,
  savePointZone,
  saveZoneChoice,
  ZoneChoice,
} from "@/lib/preferences";
import { fetchReport } from "@/lib/reports-api";
import { useWatchPosition } from "@/lib/useWatchPosition";
import { useLiveReports } from "@/lib/useLiveReports";
import { astuceCartePermise, ecrireAstuceCarteVue, heureCourte, lireAstuceCarte } from "@/lib/legende";
import { ASTUCE_SIGNALER_EVENT } from "@/lib/tuto";
import type { Point } from "@/lib/trajet";
import { Category, Report, REPORT_TYPE_CATEGORY } from "@/lib/types";
import { useRetourFerme } from "@/lib/useRetourFerme";

// On ne relance la recherche que si l'on s'est déplacé d'au moins 250 m.
const REQUERY_DISTANCE_M = 250;

const CATEGORIES: Category[] = ["danger", "perturbation", "meteo"];

export function CarteLive() {
  const { status: geoStatus, position, retry } = useWatchPosition();
  // Démonstration Mont-Dore (lien /demo) : scénario fictif, vue cadrée sur
  // la commune, sans vigilance Météo-France ni trajet personnel.
  const demo = useDemo();
  const [zone, setZone] = useState<ZoneChoice>(5);
  const [mapStyle, setMapStyle] = useState<MapStyle>(DEFAULT_MAP_STYLE);
  const [follow, setFollow] = useState(true);
  const [queryCenter, setQueryCenter] = useState<LatLng | null>(null);
  const [filter, setFilter] = useState<Category | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [linkedReport, setLinkedReport] = useState<Report | null>(null);
  const [banner, setBanner] = useState<string | null>(null);
  const selectedSnapshot = useRef<Report | null>(null);

  // « Ma zone » choisie sur la carte (lib/preferences.ts) : centre de la
  // zone tant que l'appareil ne donne pas sa position. JAMAIS utilisée à la
  // place de la vraie position pour voter, « Tu passes par là ? » ou les
  // travaux proches : seulement pour la carte et la liste.
  const [pointZone, setPointZone] = useState<LatLng | null>(null);
  const centre: LatLng | null = position ?? pointZone;
  const zoneChoisie = !position && Boolean(pointZone);
  // Aide « Position bloquée / introuvable » et choix de la zone sur la carte
  const [aideOuverte, setAideOuverte] = useState(false);
  const [choixZone, setChoixZone] = useState(false);
  const [erreurChoix, setErreurChoix] = useState<string | null>(null);
  const lireCentreRef = useRef<(() => LatLng | null) | null>(null);
  const [ordi, setOrdi] = useState(false);

  // Légende de la carte (bouton « ? ») et astuce « cercle + SOS » montrée
  // une fois, après l'accueil et la bulle du « + » (lib/legende.ts).
  const [legendeOuverte, setLegendeOuverte] = useState(false);
  const [astuce, setAstuce] = useState(false);
  useEffect(() => {
    const maj = () => setAstuce(lireAstuceCarte());
    maj();
    window.addEventListener(ASTUCE_SIGNALER_EVENT, maj);
    return () => window.removeEventListener(ASTUCE_SIGNALER_EVENT, maj);
  }, []);
  const fermerAstuce = useCallback(() => {
    setAstuce(false);
    ecrireAstuceCarteVue();
  }, []);
  const ouvrirLegende = useCallback(() => {
    setLegendeOuverte(true);
    fermerAstuce();
  }, [fermerAstuce]);
  const fermerLegende = useCallback(() => setLegendeOuverte(false), []);

  // Trajet favori : ligne sur la carte (à la demande) et ses signalements,
  // ajoutés à la carte quand la ligne est affichée (même hors zone).
  const [trajetLigne, setTrajetLigne] = useState<Point[] | null>(null);
  const [cadrageTrajet, setCadrageTrajet] = useState(0);
  const [trajetReports, setTrajetReports] = useState<Report[]>([]);
  const [trajetDemande, setTrajetDemande] = useState(false);
  const montrerTrajet = useCallback((points: Point[] | null, cadrer: boolean) => {
    setTrajetLigne(points);
    if (points && cadrer) setCadrageTrajet((n) => n + 1);
  }, []);

  // Ton cagou à ta position, selon ton niveau (lib/niveaux.ts) ; point bleu
  // simple si tu l'as choisi dans le Profil.
  const niveau = useNiveau();
  const avatar = useMemo(
    () => (niveau.pret && niveau.cagouSurCarte ? avatarSvg(niveau.rang, 54) : null),
    [niveau.pret, niveau.cagouSurCarte, niveau.rang],
  );

  // Bandeaux au-dessus de la carte : un seul à la fois, le plus important
  // d'abord (lib/bandeaux.ts). Chacun dit s'il a quelque chose à montrer.
  const [presences, setPresences] = useState<Presences>(AUCUN_BANDEAU);
  const presence = useCallback((b: Bandeau, v: boolean) => {
    setPresences((p) => (p[b] === v ? p : { ...p, [b]: v }));
  }, []);
  const presenceAnnonce = useCallback(
    (niveau: "alerte" | "info" | null) => {
      presence("annonce-alerte", niveau === "alerte");
      presence("annonce-info", niveau === "info");
    },
    [presence],
  );
  const presenceDemande = useCallback((v: boolean) => presence("demande", v), [presence]);
  const presenceTravaux = useCallback((v: boolean) => presence("travaux", v), [presence]);
  const presenceImpact = useCallback((v: boolean) => presence("impact", v), [presence]);

  // Mode conduite : la carte prend tout l'écran et suit le conducteur.
  const conduite = useModeConduite();
  const enConduite = conduite.actif;
  const [reglagesConduite, setReglagesConduite] = useState(false);

  // Ordinateur (960 px et plus) : panneau de gauche ouvert ou replié (la
  // carte prend alors tout l'écran). Choix gardé sur l'appareil. Après un
  // clic, le focus passe au bouton qui fait l'inverse (clavier).
  const [panneauReplie, setPanneauReplie] = useState(false);
  const boutonOuvrirRef = useRef<HTMLButtonElement>(null);
  const boutonReplierRef = useRef<HTMLButtonElement>(null);
  const [focusApres, setFocusApres] = useState(false);
  const changerPanneau = useCallback((replie: boolean) => {
    setPanneauReplie(replie);
    savePanneauReplie(replie);
    setFocusApres(true);
  }, []);
  useEffect(() => {
    if (!focusApres) return;
    setFocusApres(false);
    (panneauReplie ? boutonOuvrirRef : boutonReplierRef).current?.focus();
  }, [focusApres, panneauReplie]);

  useEffect(() => {
    // Sur un ordinateur, la position est approximative : toute la Calédonie
    // tant que la personne n'a pas choisi de zone.
    setZone(readZoneChoice(estOrdiSouris() ? "nc" : undefined));
    setMapStyle(readMapStyle());
    setPanneauReplie(readPanneauReplie());
    setPointZone(readPointZone());
    setOrdi(estOrdiSouris());
  }, []);
  const changeZone = useCallback((z: ZoneChoice) => {
    setZone(z);
    setFollow(true);
    saveZoneChoice(z);
  }, []);

  // En conduite, toujours la vue autour de soi (la vue Calédonie ne suit pas).
  const isNc = zone === "nc" && !enConduite;
  const radiusKm = zone === "nc" ? readRadiusKm() : zone;

  // Lien partagé (?signalement=<id>) : ouvre directement la fiche.
  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const id = params.get("signalement");
    // Lien du trajet favori (notification avant départ, écran Alertes)
    if (params.get("trajet") === "1") {
      setTrajetDemande(true);
      if (!id) window.history.replaceState(null, "", window.location.pathname);
    }
    if (params.get("ajoute") === "1") {
      setBanner("Ton signalement est sur la carte. Merci !");
      setTimeout(() => setBanner(null), 5000);
    }
    if (!id) return;
    window.history.replaceState(null, "", window.location.pathname);
    setSelectedId(id);
    setFollow(false);
    fetchReport(id)
      .then((r) => {
        if (r) setLinkedReport(r);
        else setBanner("Ce signalement n'existe plus.");
      })
      .catch(() => setBanner("Impossible d'ouvrir ce signalement."));
  }, []);

  // Centre de recherche : suit la position (ou « Ma zone »), sans relancer
  // une requête à chaque petit mouvement du GPS.
  useEffect(() => {
    if (!centre) {
      setQueryCenter(null);
      return;
    }
    setQueryCenter((current) =>
      current && distanceM(current, centre) < REQUERY_DISTANCE_M ? current : { lat: centre.lat, lng: centre.lng },
    );
  }, [centre]);

  const radiusM = radiusKm * 1000;
  const { reports: rawReports, status, error, updatedAt, refresh, patchReport } = useLiveReports(
    isNc ? null : queryCenter,
    radiusM,
  );

  // En vue Calédonie, la base ne calcule pas les distances : on les calcule
  // ici depuis la position, et on trie du plus proche au plus loin.
  const reports = useMemo(() => {
    if (!centre) return rawReports;
    const withDistance = rawReports.map((r) =>
      r.distanceM == null ? { ...r, distanceM: distanceM(centre, r) } : r,
    );
    return isNc ? [...withDistance].sort((a, b) => (a.distanceM ?? 0) - (b.distanceM ?? 0)) : withDistance;
  }, [rawReports, centre, isNc]);

  // Chiffres du bandeau du panneau replié (comme les compteurs de la liste)
  const counts = useMemo(
    () =>
      CATEGORIES.reduce(
        (acc, c) => ({ ...acc, [c]: reports.filter((r) => REPORT_TYPE_CATEGORY[r.type] === c).length }),
        {} as Record<Category, number>,
      ),
    [reports],
  );

  const visible = useMemo(
    () => (filter ? reports.filter((r) => REPORT_TYPE_CATEGORY[r.type] === filter) : reports),
    [reports, filter],
  );

  // Le signalement ouvert reste affiché même s'il disparaît de la liste
  // pendant qu'on le consulte (expiré entre-temps, hors rayon, lien partagé…).
  const selectedReport = useMemo(() => {
    if (!selectedId) return null;
    const found =
      reports.find((r) => r.id === selectedId) ??
      conduite.reports.find((r) => r.id === selectedId) ??
      (linkedReport?.id === selectedId ? linkedReport : null);
    if (found) selectedSnapshot.current = found;
    return found ?? (selectedSnapshot.current?.id === selectedId ? selectedSnapshot.current : null);
  }, [reports, conduite.reports, selectedId, linkedReport]);

  // Pour la carte : en conduite, ajoute ce que le mode conduite a trouvé
  // jusqu'à 13 km (les 10 km du point route peuvent dépasser la zone) ; et
  // le signalement ouvert par lien s'il est hors zone.
  const mapReports = useMemo(() => {
    let liste = visible;
    if (enConduite && conduite.reports.length > 0) {
      const ids = new Set(liste.map((r) => r.id));
      const enPlus = conduite.reports.filter((r) => r.type !== "sos" && !ids.has(r.id));
      if (enPlus.length > 0) liste = [...liste, ...enPlus];
    }
    if (trajetLigne && trajetReports.length > 0) {
      const ids = new Set(liste.map((r) => r.id));
      const enPlus = trajetReports.filter((r) => !ids.has(r.id));
      if (enPlus.length > 0) liste = [...liste, ...enPlus];
    }
    if (selectedReport && selectedReport.active !== false && !liste.some((r) => r.id === selectedReport.id)) {
      return [...liste, selectedReport];
    }
    return liste;
  }, [visible, selectedReport, enConduite, conduite.reports, trajetLigne, trajetReports]);

  const selectFromList = useCallback((id: string) => {
    setSelectedId(id);
    setFollow(false);
  }, []);

  // Depuis le bandeau des travaux : ouvre la fiche, même hors de la zone
  // affichée (jusqu'à 10 km), puis la rafraîchit depuis la base.
  const openFromBanner = useCallback((r: Report) => {
    setLinkedReport(r);
    setSelectedId(r.id);
    setFollow(false);
    fetchReport(r.id)
      .then((fresh) => {
        if (fresh) setLinkedReport({ ...fresh, distanceM: fresh.distanceM ?? r.distanceM });
      })
      .catch(() => {});
  }, []);

  // Depuis le bandeau « Ton signalement a servi » : ouvre la fiche, même hors zone.
  const openById = useCallback((id: string) => {
    setSelectedId(id);
    setFollow(false);
    fetchReport(id)
      .then((r) => {
        if (r) setLinkedReport(r);
      })
      .catch(() => {});
  }, []);

  const closeDetail = useCallback(() => setSelectedId(null), []);

  // Au départ du mode conduite : fiche fermée, la carte suit le conducteur.
  useEffect(() => {
    if (enConduite) {
      setSelectedId(null);
      setFollow(true);
    } else {
      setReglagesConduite(false);
    }
  }, [enConduite]);

  // En conduite, si l'on a déplacé la carte à la main, elle revient toute
  // seule sur le conducteur (sauf pendant la lecture d'une fiche).
  useEffect(() => {
    if (!enConduite || follow || selectedId) return;
    const t = window.setTimeout(() => setFollow(true), CONDUITE_RECENTRAGE_MS);
    return () => window.clearTimeout(t);
  }, [enConduite, follow, selectedId]);

  // « Ma position » : revient sur la zone autour de soi (dernier rayon
  // choisi). Sans position : on la redemande ; sans « Ma zone » non plus,
  // l'aide explique comment l'autoriser ou choisir sa zone sur la carte.
  const recenter = useCallback(() => {
    if (!position) {
      retry();
      if (!pointZone) {
        setAideOuverte(true);
        return;
      }
    }
    if (isNc) changeZone(readRadiusKm());
    else setFollow(true);
  }, [position, pointZone, retry, isNc, changeZone]);

  // La position arrive : l'aide n'a plus lieu d'être.
  useEffect(() => {
    if (position) setAideOuverte(false);
  }, [position]);

  const ouvrirAide = useCallback(() => {
    retry();
    setAideOuverte(true);
  }, [retry]);
  const fermerAide = useCallback(() => setAideOuverte(false), []);

  // Choisir « Ma zone » : un repère fixe au centre de la carte, on déplace
  // la carte dessous (ou on clique), puis « Choisir cet endroit ».
  const demarrerChoix = useCallback(() => {
    setAideOuverte(false);
    setSelectedId(null);
    setFollow(false);
    setErreurChoix(null);
    setChoixZone(true);
  }, []);
  const annulerChoix = useCallback(() => {
    setChoixZone(false);
    setErreurChoix(null);
  }, []);
  const validerChoix = useCallback(() => {
    const p = lireCentreRef.current?.();
    if (!p) return;
    if (!dansLaCaledonie(p) || !savePointZone(p)) {
      setErreurChoix("Choisis un endroit en Nouvelle-Calédonie.");
      return;
    }
    setPointZone({ lat: p.lat, lng: p.lng });
    setChoixZone(false);
    setErreurChoix(null);
    // Montre la zone (dernier rayon choisi), même depuis la vue Calédonie.
    changeZone(zone === "nc" ? readRadiusKm() : zone);
  }, [zone, changeZone]);
  const retirerZone = useCallback(() => {
    effacerPointZone();
    setPointZone(null);
    if (!position) changeZone("nc");
  }, [position, changeZone]);

  // Bouton Retour du téléphone, ou Échap : annule le choix de la zone.
  useRetourFerme(choixZone, annulerChoix);
  useEffect(() => {
    if (!choixZone) return;
    const touche = (e: KeyboardEvent) => {
      if (e.key === "Escape") annulerChoix();
    };
    window.addEventListener("keydown", touche);
    return () => window.removeEventListener("keydown", touche);
  }, [choixZone, annulerChoix]);

  // Le mode conduite suit la vraie position : pas de choix de zone en même temps.
  useEffect(() => {
    if (enConduite) {
      setChoixZone(false);
      setAideOuverte(false);
      setLegendeOuverte(false);
    }
  }, [enConduite]);

  // Astuce « cercle + SOS » : pas en démonstration (mairie), ni pendant la
  // conduite, le choix de la zone, l'aide de la position ou une fiche ; et
  // seulement quand aucun bandeau n'est affiché au-dessus de la carte.
  const montrerAstuce =
    astuce &&
    astuceCartePermise(bandeauAffiche(presences) !== null) &&
    !demo &&
    !enConduite &&
    !choixZone &&
    !aideOuverte &&
    !selectedId &&
    !legendeOuverte;

  // Téléphone et tablette en portrait : en-tête et bandeaux, carte, puis
  // liste en dessous. Ordinateur et tablette en paysage (960 px et plus) :
  // grille à deux colonnes, panneau à gauche (en-tête, menu, bandeaux puis
  // liste), carte à droite sur toute la hauteur ; panneau replié : la carte
  // prend tout l'écran avec un petit bandeau (BandeauPanneauReplie). Même
  // ordre dans la page dans tous les cas (lecteurs d'écran, clavier). En
  // conduite, toujours la carte en plein écran. Pendant le choix de « Ma
  // zone », téléphone et tablette passent aussi la carte en plein écran
  // (sinon la consigne cache le repère) ; l'ordinateur garde son panneau.
  const grille = panneauReplie
    ? "lg:grid-cols-1"
    : "lg:grid-cols-[400px_minmax(0,1fr)] xl:grid-cols-[440px_minmax(0,1fr)]";
  return (
    <div
      className={`h-[calc(100dvh_-_var(--demo-h))] flex flex-col ${
        enConduite ? "" : `${choixZone ? "" : "pb-nav-carte"} lg:!pb-0 lg:grid ${grille} lg:grid-rows-[auto_minmax(0,1fr)]`
      }`}
    >
      {enConduite && (
        <BandeauConduite
          conduite={conduite}
          reglagesOuverts={reglagesConduite}
          onFermerReglages={() => setReglagesConduite(false)}
        />
      )}

      {/* Masqués (pas démontés) pendant la conduite, pour laisser la carte.
          Sur ordinateur : haut de la colonne de gauche. */}
      <div
        id="panneau-accueil"
        className={
          enConduite
            ? "hidden"
            : `${choixZone ? "hidden" : "contents"} lg:block lg:col-start-1 lg:row-start-1 lg:bg-panel lg:border-r lg:border-line ${
                panneauReplie ? "lg:!hidden" : ""
              }`
        }
      >
      <header className="flex items-center justify-between px-4 pt-4 pb-2 shrink-0">
        <h1 className="sr-only">Vigie NC : l&apos;état des routes en Nouvelle-Calédonie, en direct</h1>
        <Logo />
        {/* Les alertes sont dans la barre du bas : pas de deuxième cloche ici. */}
        <div className="flex items-center gap-2">
          {demo ? (
            <span
              className="font-mono text-[12px] tracking-wider text-ochre bg-ochre/10 border border-ochre/30 px-2 py-1 rounded-full"
              title="Démonstration : scénario fictif, rien n'est enregistré"
            >
              DÉMO
            </span>
          ) : isSupabaseConfigured ? (
            <span className="flex items-center gap-1.5 font-mono text-[12px] tracking-wider text-lagoon-dim bg-lagoon/10 border border-lagoon/30 px-2 py-1 rounded-full">
              <span className="w-1.5 h-1.5 rounded-full bg-lagoon animate-blink" />
              EN DIRECT
            </span>
          ) : (
            <span
              className="font-mono text-[12px] tracking-wider text-ochre bg-ochre/10 border border-ochre/30 px-2 py-1 rounded-full"
              title="Base de données non branchée : données de démonstration, rien n'est enregistré"
            >
              MODE DÉMO
            </span>
          )}
          {/* Ordinateur : replier le panneau, la carte prend tout l'écran */}
          <button
            ref={boutonReplierRef}
            type="button"
            onClick={() => changerPanneau(true)}
            aria-expanded={true}
            aria-controls="panneau-accueil"
            aria-label="Replier le panneau pour agrandir la carte"
            className="hidden lg:flex items-center gap-1.5 min-h-[40px] rounded-xl border border-line bg-panel-2 hover:border-lagoon/50 px-3 text-[13.5px] font-medium text-mist"
          >
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round" strokeLinejoin="round" className="w-4 h-4" aria-hidden="true">
              <path d="M15 6l-6 6 6 6" />
            </svg>
            Replier
          </button>
        </div>
      </header>

      {/* Ordinateur : le menu est ici, pas de barre à part */}
      <NavOrdi />

      {/* Un seul bandeau à la fois (lib/bandeaux.ts) : annonce urgente,
          « Tu passes par là ? », annonce info, travaux, merci. Les autres
          attendent leur tour sans rien perdre. */}

      {/* Annonces générales : vues par tout le monde, quelle que soit la zone ;
          celles d'une commune, seulement dans son périmètre (position, sinon Ma zone) */}
      <AnnonceBanner
        masque={!presences["annonce-alerte"] && masquePar("annonce-info", presences)}
        onPresence={presenceAnnonce}
        centre={centre}
      />

      {/* « Tu passes par là ? » : jamais pendant la conduite */}
      {!enConduite && (
        <DemandeConfirmation
          reports={reports}
          position={position}
          onVoted={patchReport}
          masque={masquePar("demande", presences)}
          onPresence={presenceDemande}
        />
      )}

      {/* Travaux près de toi (10 km), à l'ouverture de l'appli */}
      <TravauxBanner
        position={position}
        onOpen={openFromBanner}
        masque={masquePar("travaux", presences)}
        onPresence={presenceTravaux}
      />

      {/* Mes signalements confirmés par d'autres (gardés sur le téléphone) */}
      <ImpactBanner onOpen={openById} masque={masquePar("impact", presences)} onPresence={presenceImpact} />

      {banner && (
        <div role="status" className="mx-4 mb-2 rounded-xl border border-lagoon/30 bg-lagoon/10 px-3 py-2 text-[14px] text-mist">
          {banner}
        </div>
      )}
      </div>

      <div
        className={`relative flex-1 min-h-[180px] lg:row-start-1 lg:row-span-2 ${
          panneauReplie ? "lg:col-start-1" : "lg:col-start-2"
        }`}
      >
        <LiveMap
          reports={mapReports}
          position={position}
          scope={isNc ? "nc" : "zone"}
          radiusM={radiusM}
          mapStyle={mapStyle}
          selectedId={selectedId}
          follow={follow}
          onSelect={setSelectedId}
          onFollowChange={setFollow}
          highlightIds={enConduite ? conduite.idsDevant : undefined}
          avatar={avatar}
          ligne={trajetLigne}
          cadrerLigne={cadrageTrajet}
          pointZone={enConduite ? null : pointZone}
          choixZone={choixZone}
          lireCentreRef={lireCentreRef}
        />
        <div
          className={`absolute top-2.5 left-3 right-3 z-10 flex items-start justify-between gap-2 pointer-events-none ${
            choixZone ? "hidden" : ""
          }`}
        >
          <div className="pointer-events-auto flex flex-col items-start gap-2.5">
            {/* Ordinateur, panneau replié : logo, chiffres, bouton pour rouvrir */}
            {!enConduite && panneauReplie && (
              <BandeauPanneauReplie
                counts={counts}
                misAJour={updatedAt ? heureCourte(updatedAt) : null}
                onOuvrir={() => changerPanneau(false)}
                boutonRef={boutonOuvrirRef}
              />
            )}
            {!enConduite && (
              <ZoneSelector
                value={zone}
                onChange={changeZone}
                hasPosition={Boolean(centre)}
                vueEnsemble={demo ? "mont-dore" : "nc"}
                onSansPosition={ouvrirAide}
              />
            )}
            {/* Ordinateur : vigilance Météo-France sous le choix de la vue
                (la vignette ne se charge pas sur téléphone : masquée).
                Pas en démonstration : la vraie vigilance contredirait le
                scénario fictif. */}
            {!enConduite && !demo && (
              <div className="hidden lg:block">
                <VigilanceMeteo className="w-[326px] shadow-[0_12px_28px_-14px_rgba(0,0,0,0.85)]" />
              </div>
            )}
          </div>
          <div className="pointer-events-auto flex flex-col gap-2">
            <RecenterButton
              active={!isNc && follow && Boolean(centre)}
              onClick={recenter}
              label={position ? "Revenir sur ma position" : zoneChoisie ? "Revenir sur ma zone" : "Activer ma position"}
            />
            {/* En conduite, les commandes sont dans la barre du bas (gros
                boutons). Sur ordinateur, pas de mode conduite. */}
            {!enConduite && !conduite.dansAppli && (
              <div className="lg:hidden">
                <BoutonConduite onClick={conduite.demarrer} />
              </div>
            )}
            {/* Ordinateur : plein écran (écran de salle de crise) */}
            {!enConduite && (
              <div className="hidden lg:block">
                <PleinEcranButton />
              </div>
            )}
            {/* Légende : zone et cercle, couleurs, SOS, position, mise à jour */}
            {!enConduite && <BoutonLegende ouverte={legendeOuverte} onClick={ouvrirLegende} />}
          </div>
        </div>
        {/* Position bloquée ou introuvable : comment l'autoriser, ou choisir sa zone */}
        {aideOuverte && !choixZone && !enConduite && (
          <AidePosition
            geoStatus={geoStatus}
            ordi={ordi}
            onChoisir={demarrerChoix}
            onReessayer={retry}
            onFermer={fermerAide}
          />
        )}

        {/* Choix de « Ma zone » : repère fixe au centre, consigne et boutons en haut */}
        {choixZone && (
          <>
            <div
              className="pointer-events-none absolute left-1/2 top-1/2 z-[11] -translate-x-1/2 -translate-y-full [&_svg]:block"
              aria-hidden="true"
              dangerouslySetInnerHTML={{ __html: PIN_ZONE_SVG }}
            />
            <section
              role="dialog"
              aria-modal="false"
              aria-labelledby="choix-zone-titre"
              className="absolute inset-x-3 top-2.5 z-20 mx-auto max-w-[460px] rounded-2xl border border-line bg-panel/95 backdrop-blur p-3.5 shadow-[0_16px_36px_-14px_rgba(0,0,0,0.9)]"
            >
              <h2 id="choix-zone-titre" className="font-display font-semibold text-[16px]">
                Choisis ta zone
              </h2>
              <p className="mt-0.5 text-[14px] text-mist-dim leading-relaxed">
                Déplace la carte (ou {ordi ? "clique" : "touche-la"}) pour mettre le repère sur l&apos;endroit à
                surveiller : ta commune, ton quartier, ta route. Zoome pour être plus précis.
              </p>
              {erreurChoix && (
                <p className="mt-1.5 text-[14px] text-danger" role="alert">
                  {erreurChoix}
                </p>
              )}
              <div className="mt-3 flex gap-2">
                <button
                  type="button"
                  onClick={validerChoix}
                  className="flex-1 min-h-[44px] rounded-xl bg-primary px-3 font-display font-semibold text-[15px] text-white active:bg-primary-strong"
                >
                  Choisir cet endroit
                </button>
                <button
                  type="button"
                  onClick={annulerChoix}
                  className="min-h-[44px] rounded-xl border border-line bg-panel-2 px-4 font-display font-semibold text-[15px] text-mist"
                >
                  Annuler
                </button>
              </div>
            </section>
          </>
        )}

        <Link
          href="/sos"
          aria-label="SOS — je suis en danger : préparer un SMS pour mes proches ou appeler les secours"
          title="SOS : SMS avec ta position pour tes proches, appel du 15, 17 ou 18. Rien n'est publié."
          className="absolute left-3 bottom-7 z-10 w-[52px] h-[52px] rounded-full flex items-center justify-center font-display font-bold text-[15px] text-white border-[3px] border-void shadow-[0_8px_20px_-6px_rgba(229,72,77,0.8)]"
          style={{ background: "radial-gradient(circle at 35% 30%, #F26A6E, #D3343A)" }}
        >
          SOS
        </Link>

        {montrerAstuce && <AstuceCarte variante="carte" onLegende={ouvrirLegende} onFermer={fermerAstuce} />}
      </div>

      {enConduite && (
        <BarreConduite
          conduite={conduite}
          reglagesOuverts={reglagesConduite}
          onReglages={() => setReglagesConduite((o) => !o)}
        />
      )}

      <div className={enConduite ? "hidden" : choixZone ? "hidden lg:contents" : "contents"}>
      <HomeSheet
        allReports={reports}
        reports={visible}
        status={status}
        error={error}
        updatedAt={updatedAt}
        geoStatus={geoStatus}
        radiusKm={radiusKm}
        scope={isNc ? "nc" : "zone"}
        hasCenter={!isNc && Boolean(queryCenter)}
        zoneChoisie={zoneChoisie}
        onChoisirZone={demarrerChoix}
        onRetirerZone={retirerZone}
        filter={filter}
        onFilter={setFilter}
        onSelect={selectFromList}
        onEnableLocation={retry}
        onRetry={refresh}
        replieOrdi={panneauReplie}
        /* Astuce « cercle + SOS » : sur la carte, à côté du SOS, à toutes les
           tailles (la carte du téléphone est assez grande depuis que la liste
           est repliée par défaut). */
        apresListe={demo ? null : <InvitationTrajet />}
        trajet={
          demo ? null : (
            <TrajetResume
              actualisation={updatedAt}
              demandeOuverture={trajetDemande}
              ligneAffichee={Boolean(trajetLigne)}
              onLigne={montrerTrajet}
              onReports={setTrajetReports}
              onOpen={openFromBanner}
            />
          )
        }
      />

      <BottomNav rail={false} />
      </div>

      {selectedReport && (
        <ReportDetail
          key={selectedReport.id}
          report={selectedReport}
          userPosition={position}
          onClose={closeDetail}
          onUpdated={(patch) => {
            patchReport(selectedReport.id, patch);
            setLinkedReport((r) => (r && r.id === selectedReport.id ? { ...r, ...patch } : r));
          }}
          onRemoved={() => {
            patchReport(selectedReport.id, null);
            setSelectedId(null);
          }}
        />
      )}

      {legendeOuverte && <LegendeCarte onFermer={fermerLegende} updatedAt={updatedAt} demo={demo} />}

      <WelcomeNotice />
    </div>
  );
}
