"use client";

import Link from "next/link";
import { useCallback, useEffect, useMemo, useState } from "react";
import { PositionPicker } from "@/components/PositionPicker";
import { Logo, PrimaryButton, SecondaryButton, TypeIcon, TypeTile } from "@/components/ui";
import { dansPerimetre, textePerimetre } from "@/lib/annonces-zone";
import { ajouterJours, aujourdhuiNoumea, CHANTIER_JOURS_MAX } from "@/lib/chantier";
import { couleurSur } from "@/lib/contraste";
import { formatAge, LatLng } from "@/lib/geo";
import { reversePlace, searchPlace } from "@/lib/place";
import {
  dureeParDefaut,
  dureesPour,
  heuresDe,
  libelleJusqua,
  manque,
  messagePublie,
  peutPrevenir,
  PRO_DESCRIPTION_MAX,
  PRO_LIEU_MAX,
  PRO_SOURCE_MAX,
  requetesLieu,
  sourcePublique,
  type DureeId,
  type PublicationType,
} from "@/lib/pro";
import { analyzeRelayText } from "@/lib/relay-parser";
import {
  errorMessage,
  modAct,
  modVerify,
  proProlonger,
  proPublications,
  proPublier,
  type ProPublication,
  type ProPublie,
} from "@/lib/reports-api";
import { Perimetre, REPORT_TYPE_HEX, REPORT_TYPE_LABELS, REPORT_TYPE_SHORT, SIGNALABLE_TYPES } from "@/lib/types";
import { GeoPosition, useGeolocation } from "@/lib/useGeolocation";

// Même code personnel que l'écran de modération : un agent déjà connecté
// là-bas l'est aussi ici. Il reste sur l'appareil, jamais affiché.
const CODE_KEY = "vigie-nc:code-moderation";

function readCode(): string | null {
  try {
    return window.localStorage.getItem(CODE_KEY);
  } catch {
    return null;
  }
}

function saveCode(code: string | null): void {
  try {
    if (code) window.localStorage.setItem(CODE_KEY, code);
    else window.localStorage.removeItem(CODE_KEY);
  } catch {
    // stockage indisponible : le code vaut pour cette visite seulement
  }
}

type Onglet = "publier" | "en_cours";

/**
 * Vigie NC Pro (décision de Patrice du 08/12/2026) : l'espace des communes et
 * des partenaires. Une commune publie elle-même un point officiel sur la
 * carte publique, tout de suite « Vérifié · <commune> », puis le prolonge ou
 * le retire. Même code personnel que /moderation ; la base vérifie tout
 * (périmètre de la commune, source, limites).
 */
export default function ProPage() {
  const [code, setCode] = useState<string | null>(null);
  const [nom, setNom] = useState<string | null>(null);
  const [perimetre, setPerimetre] = useState<Perimetre | null>(null);
  const [checking, setChecking] = useState(true);
  const [input, setInput] = useState("");
  const [loginError, setLoginError] = useState<string | null>(null);
  const [onglet, setOnglet] = useState<Onglet>("publier");

  const [publications, setPublications] = useState<ProPublication[]>([]);
  const [chargement, setChargement] = useState(false);
  const [erreurListe, setErreurListe] = useState<string | null>(null);

  // Reconnexion automatique avec le code gardé sur l'appareil
  useEffect(() => {
    const saved = readCode();
    if (!saved) {
      setChecking(false);
      return;
    }
    modVerify(saved)
      .then((m) => {
        setCode(saved);
        setNom(m.nom);
        setPerimetre(m.perimetre);
      })
      .catch(() => saveCode(null))
      .finally(() => setChecking(false));
  }, []);

  const charger = useCallback(async () => {
    if (!code) return;
    setChargement(true);
    setErreurListe(null);
    try {
      setPublications(await proPublications(code));
    } catch (e) {
      setErreurListe(errorMessage(e, "Impossible de charger la liste — vérifie ta connexion."));
    } finally {
      setChargement(false);
    }
  }, [code]);

  useEffect(() => {
    charger();
  }, [charger]);

  async function login() {
    const c = input.trim();
    if (!c) return;
    setChecking(true);
    setLoginError(null);
    try {
      const m = await modVerify(c);
      saveCode(c);
      setCode(c);
      setNom(m.nom);
      setPerimetre(m.perimetre);
      setInput("");
    } catch (e) {
      setLoginError(errorMessage(e, "Vérification impossible — vérifie ta connexion."));
    } finally {
      setChecking(false);
    }
  }

  function logout() {
    saveCode(null);
    setCode(null);
    setNom(null);
    setPerimetre(null);
    setPublications([]);
  }

  const enCours = publications.filter((p) => p.actif).length;

  const entete = (
    <header className="flex items-center gap-3 px-4 pt-4 pb-3">
      <Logo />
      <span className="rounded-md bg-ochre px-2 py-0.5 text-[12px] font-bold tracking-[0.08em] text-void">PRO</span>
      {code && (
        <button type="button" onClick={logout} className="ml-auto min-h-[44px] px-3 text-[13px] text-mist-dim underline">
          Quitter
        </button>
      )}
    </header>
  );

  // ------------------------------------------------------------------
  // Connexion
  // ------------------------------------------------------------------
  if (!code) {
    return (
      <main className="min-h-[100dvh] pb-10">
        {entete}
        <div className="mx-4 mt-2 max-w-[32rem] rounded-xl border border-line bg-panel px-4 py-5">
          <h1 className="font-display text-[22px] font-bold">Vigie NC Pro</h1>
          <p className="mt-1 text-[14.5px] leading-relaxed text-mist-dim">
            L&apos;espace des communes et des partenaires : publier des points officiels sur la carte, tout de
            suite « Vérifié », et les suivre.
          </p>
          <label htmlFor="code-pro" className="mt-4 block text-[14px] text-mist-dim">
            Ton code personnel
          </label>
          <input
            id="code-pro"
            type="password"
            autoComplete="off"
            autoCapitalize="characters"
            spellCheck={false}
            value={input}
            onChange={(e) => setInput(e.target.value)}
            onKeyDown={(e) => e.key === "Enter" && login()}
            className="mt-2 w-full rounded-xl border border-line bg-panel-2 px-3 py-3 font-mono text-[15px] focus:outline-none focus:border-lagoon"
          />
          {loginError && (
            <p className="mt-2 text-[14px] text-danger" role="alert">
              {loginError}
            </p>
          )}
          <PrimaryButton className="mt-3" disabled={checking || !input.trim()} onClick={login}>
            {checking ? "Vérification…" : "Entrer"}
          </PrimaryButton>
          <p className="mt-3 text-[13px] leading-relaxed text-mist-dim">
            Le code t&apos;a été remis en main propre par l&apos;équipe Vigie NC. Il reste sur cet appareil : ne le
            partage pas. Pas encore de code ? Écris à l&apos;équipe depuis la page{" "}
            <Link href="/mentions-legales" className="text-lagoon underline">
              Mentions légales
            </Link>
            .
          </p>
        </div>
      </main>
    );
  }

  // ------------------------------------------------------------------
  // Espace Pro
  // ------------------------------------------------------------------
  return (
    <main className="min-h-[100dvh] pb-12">
      {entete}

      <div className="mx-4 rounded-xl border border-line bg-panel px-4 py-3">
        <p className="text-[12px] uppercase tracking-[0.08em] text-mist-dim">
          {perimetre ? "Espace commune" : "Équipe Vigie NC"}
        </p>
        <p className="mt-0.5 font-display text-[18px] font-semibold">
          {perimetre ? perimetre.nom : "Toute la Nouvelle-Calédonie"}
        </p>
        <p className="mt-0.5 text-[13px] text-mist-dim">
          Connecté : {nom}
          {perimetre ? ` · ${textePerimetre(perimetre)}` : ""}
        </p>
      </div>

      <div className="mx-4 mt-3 grid grid-cols-2 gap-1.5 md:max-w-[32rem]" role="tablist">
        <button
          type="button"
          role="tab"
          aria-selected={onglet === "publier"}
          onClick={() => setOnglet("publier")}
          className={`min-h-[44px] rounded-lg border text-[14px] font-medium ${
            onglet === "publier" ? "bg-primary border-primary text-white" : "border-line bg-panel-2 text-mist-dim"
          }`}
        >
          Publier un point
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={onglet === "en_cours"}
          onClick={() => setOnglet("en_cours")}
          className={`min-h-[44px] rounded-lg border text-[14px] font-medium ${
            onglet === "en_cours" ? "bg-primary border-primary text-white" : "border-line bg-panel-2 text-mist-dim"
          }`}
        >
          En cours{enCours ? ` (${enCours})` : ""}
        </button>
      </div>

      {onglet === "publier" ? (
        <PublierPanel code={code} perimetre={perimetre} onPublie={charger} voirEnCours={() => setOnglet("en_cours")} />
      ) : (
        <PublicationsPanel
          code={code}
          publications={publications}
          chargement={chargement}
          erreur={erreurListe}
          recharger={charger}
        />
      )}

      <p className="mx-4 mt-8 text-[13px] leading-relaxed text-mist-dim">
        Signalements des habitants à vérifier, annonces à la commune et chantiers :{" "}
        <Link href="/moderation" className="text-lagoon underline">
          écran de modération
        </Link>
        .
      </p>
    </main>
  );
}

// ---------------------------------------------------------------------
// Publier un point officiel
// ---------------------------------------------------------------------

function PublierPanel({
  code,
  perimetre,
  onPublie,
  voirEnCours,
}: {
  code: string;
  perimetre: Perimetre | null;
  onPublie: () => void;
  voirEnCours: () => void;
}) {
  const { locate } = useGeolocation();
  const [communiqueOuvert, setCommuniqueOuvert] = useState(false);
  const [communique, setCommunique] = useState("");
  const [type, setType] = useState<PublicationType | null>(null);
  const [lieu, setLieu] = useState("");
  const [pin, setPin] = useState<LatLng | null>(null);
  const [gps, setGps] = useState<GeoPosition | null>(null);
  const [recherche, setRecherche] = useState(false);
  const [note, setNote] = useState<string | null>(null);
  const [description, setDescription] = useState("");
  const [duree, setDuree] = useState<DureeId>(dureeParDefaut(null));
  const aujourdhui = aujourdhuiNoumea();
  const [fin, setFin] = useState(ajouterJours(aujourdhui, 7));
  const [prevenir, setPrevenir] = useState(true);
  const [sourceSaisie, setSourceSaisie] = useState("");
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [publie, setPublie] = useState<ProPublie | null>(null);

  const source = sourcePublique(perimetre, sourceSaisie);
  const dansCommune = !perimetre || !pin || dansPerimetre(perimetre, pin);
  const cadre = useMemo(
    () => (perimetre ? { centre: { lat: perimetre.lat, lng: perimetre.lng }, rayonM: perimetre.rayonM } : null),
    [perimetre],
  );
  const aPrevenir = peutPrevenir(type) && prevenir;
  const manqueTexte = manque({ type, position: pin, dansCommune, lieu, description, duree, fin, source });

  function choisirType(t: PublicationType) {
    setType(t);
    setDuree(dureeParDefaut(t));
  }

  async function trouver(texte: string, autres: string[] = []) {
    const requetes = requetesLieu(texte, perimetre, autres);
    if (!requetes.length) {
      setNote("Écris d'abord le lieu (route, radier, quartier…).");
      return;
    }
    setRecherche(true);
    setErreur(null);
    setNote(null);
    const trouve = await searchPlace(requetes);
    setRecherche(false);
    if (trouve) {
      const p = { lat: trouve.lat, lng: trouve.lng };
      setPin(p);
      setNote(
        perimetre && !dansPerimetre(perimetre, p)
          ? `Trouvé « ${trouve.query} », mais en dehors de ta commune : vérifie le nom ou touche la carte au bon endroit.`
          : `Placé sur « ${trouve.query} » : vérifie sur la carte et déplace le repère si besoin.`,
      );
    } else {
      setNote("Lieu non trouvé sur la carte : touche la carte à l'endroit exact.");
    }
  }

  function lireCommunique() {
    const a = analyzeRelayText(communique);
    if (a.type) choisirType(a.type);
    if (a.label) setLieu(a.label.slice(0, PRO_LIEU_MAX));
    if (a.label || a.queries.length) {
      trouver(a.label ?? "", a.queries);
    } else {
      setNote(
        a.type
          ? `Type repéré : ${REPORT_TYPE_LABELS[a.type]}. Lieu non repéré : écris-le ci-dessous.`
          : "Rien de repéré dans ce texte : remplis le formulaire à la main.",
      );
    }
  }

  async function maPosition() {
    setErreur(null);
    try {
      const p = await locate();
      setGps(p);
      placer({ lat: p.lat, lng: p.lng });
    } catch {
      setNote("Position introuvable : autorise la localisation, ou touche la carte au bon endroit.");
    }
  }

  // Point placé à la main : le nom du lieu est proposé s'il est encore vide.
  function placer(p: LatLng) {
    setPin(p);
    if (!lieu.trim()) {
      reversePlace(p.lat, p.lng).then((n) => {
        if (n) setLieu((avant) => (avant.trim() ? avant : n.slice(0, PRO_LIEU_MAX)));
      });
    }
  }

  async function publier() {
    if (manqueTexte || !type || !pin || envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const avecFin = type === "travaux" && duree === "fin";
      const res = await proPublier(code, {
        type,
        lat: pin.lat,
        lng: pin.lng,
        lieu: lieu.trim(),
        description: description.trim() || null,
        dureeH: avecFin ? null : heuresDe(type, duree),
        fin: avecFin ? fin : null,
        prevenir: aPrevenir,
        source: perimetre ? null : source,
      });
      setPublie(res);
      onPublie();
    } catch (e) {
      setErreur(errorMessage(e, "Publication impossible pour le moment — vérifie ta connexion."));
    } finally {
      setEnvoi(false);
    }
  }

  function recommencer() {
    setPublie(null);
    setCommunique("");
    setType(null);
    setLieu("");
    setPin(null);
    setNote(null);
    setDescription("");
    setDuree(dureeParDefaut(null));
    setFin(ajouterJours(aujourdhuiNoumea(), 7));
    setPrevenir(true);
    setErreur(null);
  }

  // ------------------------------------------------------------------
  // Publié
  // ------------------------------------------------------------------
  if (publie && type) {
    return (
      <section className="mx-4 mt-5 max-w-[36rem] rounded-xl border border-lagoon/40 bg-panel px-4 py-5" role="status">
        <div className="flex h-14 w-14 items-center justify-center rounded-full bg-primary">
          <svg viewBox="0 0 24 24" fill="none" stroke="#fff" strokeWidth={2.8} strokeLinecap="round" strokeLinejoin="round" className="h-7 w-7" aria-hidden="true">
            <path d="M5 12.5l4.5 4.5L19 7.5" />
          </svg>
        </div>
        <h2 className="mt-4 font-display text-[21px] font-bold">C&apos;est sur la carte</h2>
        <p className="mt-1 text-[15px] leading-relaxed">{messagePublie(publie.resultat, publie.source)}</p>
        <div className="mt-4 flex items-center gap-3 rounded-xl border border-line bg-panel-2 px-3 py-2.5">
          <TypeTile type={type} size={40} />
          <div className="min-w-0">
            <p className="text-[15px] font-semibold">
              {REPORT_TYPE_LABELS[type]} · {lieu.trim()}
            </p>
            <p className="text-[13px] text-mist-dim">
              {libelleJusqua({ expiresAt: publie.expiresAt, finAnnoncee: type === "travaux" && duree === "fin" ? fin : null, actif: true })}
              {aPrevenir ? " · abonnés autour prévenus" : ""}
            </p>
          </div>
        </div>
        <div className="mt-4 flex flex-col gap-2.5 sm:flex-row">
          <Link
            href={`/?signalement=${publie.id}`}
            className="flex min-h-[48px] flex-1 items-center justify-center rounded-xl bg-primary font-display text-[15px] font-semibold text-white"
          >
            Voir sur la carte
          </Link>
          <SecondaryButton className="flex-1" onClick={recommencer}>
            Publier un autre point
          </SecondaryButton>
        </div>
        <button type="button" onClick={voirEnCours} className="mt-3 min-h-[44px] text-[14px] text-lagoon underline">
          Voir tous les points en cours
        </button>
      </section>
    );
  }

  // ------------------------------------------------------------------
  // Formulaire
  // ------------------------------------------------------------------
  return (
    <div className="pro-publier mx-4 mt-5">
      {/* 1 · Ce qui se passe (et, en option, partir d'un communiqué) */}
      <section data-zone="type" className="rounded-xl border border-line bg-panel px-4 py-4">
        <button
          type="button"
          onClick={() => setCommuniqueOuvert((o) => !o)}
          aria-expanded={communiqueOuvert}
          className="flex min-h-[44px] w-full items-center justify-between text-left text-[14.5px] font-medium text-lagoon"
        >
          <span>Partir d&apos;un communiqué (facultatif)</span>
          <span aria-hidden="true">{communiqueOuvert ? "−" : "+"}</span>
        </button>
        {communiqueOuvert && (
          <div className="mt-2 mb-4">
            <label htmlFor="pro-communique" className="sr-only">
              Communiqué à lire
            </label>
            <textarea
              id="pro-communique"
              rows={4}
              value={communique}
              onChange={(e) => setCommunique(e.target.value)}
              placeholder="Colle ici le texte : « Le radier de la Tamoa est fermé à la circulation… »"
              className="w-full rounded-xl border border-line bg-panel-2 px-3 py-2.5 text-[15px] placeholder:text-mist-dim/60 focus:outline-none focus:border-lagoon"
            />
            <SecondaryButton className="mt-2" disabled={!communique.trim() || recherche} onClick={lireCommunique}>
              {recherche ? "Recherche du lieu…" : "Lire le texte et placer le point"}
            </SecondaryButton>
            <p className="mt-2 text-[13px] leading-relaxed text-mist-dim">
              Le texte est lu sur cet appareil et n&apos;est jamais envoyé : seul le nom du lieu part vers le service de
              cartes. Vérifie toujours ce qui est proposé.
            </p>
          </div>
        )}

        <h2 className="mt-1 text-[14.5px] font-semibold uppercase tracking-[0.06em] text-mist-dim">1 · Ce qui se passe</h2>
        <div className="mt-2 grid grid-cols-3 gap-1.5 sm:grid-cols-5" role="radiogroup" aria-label="Type d'événement">
          {SIGNALABLE_TYPES.map((t) => {
            const choisi = type === t;
            return (
              <button
                key={t}
                type="button"
                role="radio"
                aria-checked={choisi}
                onClick={() => choisirType(t)}
                className={`flex h-[64px] flex-col items-center justify-center gap-1 rounded-xl text-[13px] font-semibold ${
                  choisi ? "ring-2 ring-mist ring-offset-2 ring-offset-panel" : type ? "opacity-45" : ""
                }`}
                style={{ background: REPORT_TYPE_HEX[t], color: couleurSur(REPORT_TYPE_HEX[t]) }}
              >
                <TypeIcon type={t} className="h-5 w-5" />
                <span className="px-1 text-center leading-tight">{REPORT_TYPE_SHORT[t]}</span>
              </button>
            );
          })}
        </div>
      </section>

      {/* 2 · Où */}
      <section data-zone="lieu" className="rounded-xl border border-line bg-panel px-4 py-4">
        <label htmlFor="pro-lieu" className="block text-[14.5px] font-semibold uppercase tracking-[0.06em] text-mist-dim">
          2 · Où
        </label>
        <input
          id="pro-lieu"
          value={lieu}
          maxLength={PRO_LIEU_MAX}
          onChange={(e) => setLieu(e.target.value)}
          onKeyDown={(e) => e.key === "Enter" && trouver(lieu)}
          placeholder="Ex. : Radier de la Tamoa"
          className="mt-2 w-full rounded-xl border border-line bg-panel-2 px-3 py-3 text-[15px] placeholder:text-mist-dim/60 focus:outline-none focus:border-lagoon"
        />
        <div className="mt-2 grid grid-cols-2 gap-2">
          <SecondaryButton className="py-3 text-[14px]" disabled={!lieu.trim() || recherche} onClick={() => trouver(lieu)}>
            {recherche ? "Recherche…" : "Trouver sur la carte"}
          </SecondaryButton>
          <SecondaryButton className="py-3 text-[14px]" onClick={maPosition}>
            Ma position
          </SecondaryButton>
        </div>
        {note && <p className="mt-2 text-[14px] leading-relaxed text-mist">{note}</p>}
        {!dansCommune && (
          <p className="mt-2 rounded-lg border border-warn/50 bg-warn/10 px-3 py-2 text-[14px] text-mist" role="alert">
            Ce point est en dehors de ta commune ({perimetre ? perimetre.nom : ""}) : déplace-le dans le cercle en
            pointillés.
          </p>
        )}
      </section>

      {/* Carte : juste sous le lieu sur téléphone, à droite sur ordinateur */}
      <section data-zone="carte" aria-label="Position du point">
        <div className="relative h-[300px] overflow-hidden rounded-xl border border-line lg:h-[460px]">
          <PositionPicker value={pin} gps={gps} onChange={placer} cadre={cadre} label="Position du point officiel" />
        </div>
        <p className="mt-1.5 text-[13px] text-mist-dim">
          Touche la carte ou fais glisser le repère pour le placer au bon endroit.
        </p>
      </section>

      {/* 3 · Précisions, durée, source, alerte */}
      <section data-zone="details" className="flex flex-col gap-4 rounded-xl border border-line bg-panel px-4 py-4">
        <div>
          <label htmlFor="pro-detail" className="block text-[14.5px] font-semibold uppercase tracking-[0.06em] text-mist-dim">
            3 · Précisions pour les usagers
          </label>
          <textarea
            id="pro-detail"
            rows={3}
            value={description}
            maxLength={PRO_DESCRIPTION_MAX}
            onChange={(e) => setDescription(e.target.value)}
            placeholder="Ex. : Radier fermé, environ 40 cm d'eau. Passer par la RT1."
            className="mt-2 w-full rounded-xl border border-line bg-panel-2 px-3 py-2.5 text-[15px] placeholder:text-mist-dim/60 focus:outline-none focus:border-lagoon"
          />
          <p className="mt-1 text-[13px] text-mist-dim">
            {description.length} / {PRO_DESCRIPTION_MAX} · jamais de nom de personne ni de plaque.
          </p>
        </div>

        <div>
          <h2 className="text-[14.5px] font-semibold uppercase tracking-[0.06em] text-mist-dim">4 · Jusqu&apos;à quand</h2>
          <div className="mt-2 flex flex-wrap gap-2" role="radiogroup" aria-label="Durée sur la carte">
            {dureesPour(type).map((d) => (
              <button
                key={d.id}
                type="button"
                role="radio"
                aria-checked={duree === d.id}
                onClick={() => setDuree(d.id)}
                className={`min-h-[44px] rounded-full border px-4 text-[14px] ${
                  duree === d.id ? "border-primary bg-primary text-white" : "border-line bg-panel-2 text-mist"
                }`}
              >
                {d.label}
              </button>
            ))}
          </div>
          {type === "travaux" && duree === "fin" && (
            <div className="mt-3">
              <label htmlFor="pro-fin" className="block text-[14px] text-mist-dim">
                Fin des travaux annoncée le
              </label>
              <input
                id="pro-fin"
                type="date"
                value={fin}
                min={aujourdhui}
                max={ajouterJours(aujourdhui, CHANTIER_JOURS_MAX)}
                onChange={(e) => setFin(e.target.value)}
                className="mt-1 rounded-xl border border-line bg-panel-2 px-3 py-2.5 text-[15px] focus:outline-none focus:border-lagoon"
              />
            </div>
          )}
          <p className="mt-2 text-[13px] leading-relaxed text-mist-dim">
            Les « C&apos;est terminé » des habitants ne le retirent pas : c&apos;est toi qui le retires ou le prolonges
            (onglet « En cours »).
          </p>
        </div>

        {!perimetre && (
          <div>
            <label htmlFor="pro-source" className="block text-[14.5px] font-semibold uppercase tracking-[0.06em] text-mist-dim">
              Source officielle
            </label>
            <input
              id="pro-source"
              value={sourceSaisie}
              maxLength={PRO_SOURCE_MAX}
              onChange={(e) => setSourceSaisie(e.target.value)}
              placeholder="Ex. : Réseau routier, Ville de Païta"
              className="mt-2 w-full rounded-xl border border-line bg-panel-2 px-3 py-3 text-[15px] placeholder:text-mist-dim/60 focus:outline-none focus:border-lagoon"
            />
          </div>
        )}

        {peutPrevenir(type) && (
          <label className="flex cursor-pointer items-start gap-3 rounded-lg bg-panel-2 px-3 py-3">
            <input
              type="checkbox"
              checked={prevenir}
              onChange={(e) => setPrevenir(e.target.checked)}
              className="mt-0.5 h-[22px] w-[22px] shrink-0 accent-primary"
            />
            <span className="text-[14.5px] leading-snug">
              <strong>Prévenir les téléphones abonnés autour</strong>
              <br />
              <span className="text-mist-dim">Une notification part tout de suite vers ceux dont la zone touche ce point.</span>
            </span>
          </label>
        )}
      </section>

      {/* Aperçu et publication */}
      <section data-zone="fin" className="rounded-xl border border-line bg-panel px-4 py-4">
        <h2 className="text-[14.5px] font-semibold uppercase tracking-[0.06em] text-mist-dim">Ce que verront les habitants</h2>
        <div className="mt-2 rounded-xl border border-line bg-panel-2 px-3 py-3">
          <div className="flex items-center gap-3">
            {type ? <TypeTile type={type} size={40} /> : <span className="h-10 w-10 shrink-0 rounded-xl border border-dashed border-line" />}
            <div className="min-w-0">
              <p className="text-[15px] font-semibold">
                {type ? REPORT_TYPE_LABELS[type] : "Type à choisir"} · {lieu.trim() || "lieu à préciser"}
              </p>
              <p className="text-[13px] text-mist-dim">À l&apos;instant</p>
            </div>
          </div>
          {description.trim() && <p className="mt-2 text-[14.5px] leading-relaxed">{description.trim()}</p>}
          <span className="mt-2 inline-block rounded-full bg-lagoon/15 px-2.5 py-1 text-[13px] font-semibold text-lagoon">
            Vérifié · {source ?? "source à écrire"}
          </span>
        </div>
        <p className="mt-2 text-[13px] text-mist-dim">
          Le nom de la personne qui publie n&apos;est jamais montré au public. Chaque publication est notée dans le
          journal de la modération.
        </p>

        {erreur && (
          <p className="mt-3 text-[14px] text-danger" role="alert">
            {erreur}
          </p>
        )}
        {manqueTexte && <p className="mt-3 text-[14px] text-mist-dim">{manqueTexte}</p>}
        <PrimaryButton className="mt-3" disabled={Boolean(manqueTexte) || envoi} onClick={publier}>
          {envoi ? "Publication…" : aPrevenir ? "Publier et prévenir les abonnés" : "Publier sur la carte"}
        </PrimaryButton>
      </section>
    </div>
  );
}

// ---------------------------------------------------------------------
// Points officiels en cours
// ---------------------------------------------------------------------

function PublicationsPanel({
  code,
  publications,
  chargement,
  erreur,
  recharger,
}: {
  code: string;
  publications: ProPublication[];
  chargement: boolean;
  erreur: string | null;
  recharger: () => void;
}) {
  return (
    <section className="mx-4 mt-5">
      <div className="flex items-center justify-between text-[13.5px] text-mist-dim">
        <span>
          {chargement
            ? "Chargement…"
            : `${publications.length} point${publications.length > 1 ? "s" : ""} « Vérifié » (en cours ou finis depuis moins de 24 h)`}
        </span>
        <button type="button" onClick={recharger} disabled={chargement} className="min-h-[44px] underline disabled:opacity-50">
          Actualiser
        </button>
      </div>
      {erreur && (
        <p className="mt-2 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}
      {!chargement && !erreur && publications.length === 0 && (
        <p className="mt-6 text-center text-[14.5px] text-mist-dim">Aucun point « Vérifié » pour l&apos;instant.</p>
      )}
      <div className="mt-3 grid gap-3 lg:grid-cols-2">
        {publications.map((p) => (
          <PublicationCard key={p.id} code={code} p={p} onDone={recharger} />
        ))}
      </div>
    </section>
  );
}

function PublicationCard({ code, p, onDone }: { code: string; p: ProPublication; onDone: () => void }) {
  const [busy, setBusy] = useState<"retirer" | "prolonger" | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);

  async function retirer() {
    if (!window.confirm("Retirer ce point de la carte pour tout le monde ?")) return;
    setBusy("retirer");
    setErreur(null);
    try {
      await modAct(code, p.id, "retirer");
      onDone();
    } catch (e) {
      setErreur(errorMessage(e, "Action impossible — vérifie ta connexion."));
    } finally {
      setBusy(null);
    }
  }

  async function prolonger() {
    setBusy("prolonger");
    setErreur(null);
    try {
      await proProlonger(code, p.id, 24);
      onDone();
    } catch (e) {
      setErreur(errorMessage(e, "Action impossible — vérifie ta connexion."));
    } finally {
      setBusy(null);
    }
  }

  return (
    <article className={`rounded-xl border bg-panel px-4 py-3 ${p.actif ? "border-line" : "border-line opacity-70"}`}>
      <div className="flex items-start gap-3">
        <TypeTile type={p.type} size={40} />
        <div className="min-w-0 flex-1">
          <p className="text-[15px] font-semibold">
            {REPORT_TYPE_LABELS[p.type]} · {p.lieu ?? "lieu non précisé"}
          </p>
          <p className="text-[13px] text-mist-dim">
            {p.publie ? "Publié" : "Signalé par des habitants"} {formatAge(p.createdAt)}
            {p.publie ? "" : ", vérifié"} · {libelleJusqua(p)}
          </p>
          <span className="mt-1.5 inline-block rounded-full bg-lagoon/15 px-2.5 py-0.5 text-[13px] font-semibold text-lagoon">
            Vérifié · {p.source}
          </span>
          {p.description && <p className="mt-2 text-[14px] leading-relaxed">{p.description}</p>}
          {p.infirmations > 0 && p.actif && (
            <p className="mt-2 text-[13px] text-warn">
              « C&apos;est terminé » signalé {p.infirmations} fois par des habitants : vérifie sur place, puis retire-le
              si c&apos;est fini.
            </p>
          )}
        </div>
      </div>
      {erreur && (
        <p className="mt-2 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}
      <div className="mt-3 flex flex-wrap gap-2">
        <Link
          href={`/?signalement=${p.id}`}
          className="flex min-h-[44px] items-center rounded-lg border border-line bg-panel-2 px-3 text-[14px] text-mist"
        >
          Voir sur la carte
        </Link>
        {!p.finAnnoncee && (
          <button
            type="button"
            onClick={prolonger}
            disabled={busy !== null}
            className="min-h-[44px] rounded-lg border border-line bg-panel-2 px-3 text-[14px] text-mist disabled:opacity-50"
          >
            {busy === "prolonger" ? "…" : p.actif ? "Prolonger de 24 h" : "Remettre 24 h"}
          </button>
        )}
        {p.actif && (
          <button
            type="button"
            onClick={retirer}
            disabled={busy !== null}
            className="min-h-[44px] rounded-lg border border-line bg-panel-2 px-3 text-[14px] text-mist disabled:opacity-50"
          >
            {busy === "retirer" ? "…" : "Retirer de la carte"}
          </button>
        )}
      </div>
    </article>
  );
}
