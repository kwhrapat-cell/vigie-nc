"use client";

import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { CarteOrganisation, FormeSource, type PointCarte } from "@/components/CarteOrganisation";
import { PrimaryButton, TypeTile } from "@/components/ui";
import { formatAge } from "@/lib/geo";
import {
  libelleStatut,
  ligneRole,
  libelleCategorie,
  messageErreurOrg,
  peutEcrireSignalement,
  peutPublier,
  peutSupprimerSignalement,
  sourcePublique,
  SOURCES_CARTE,
  STATUTS_SIGNALEMENT,
  type SourceCarte,
  type StatutSignalement,
} from "@/lib/org";
import {
  annoncesOrg,
  changerStatutSignalement,
  compteConnecte,
  monOrganisation,
  publicationsOrg,
  signalementsPrives,
  supprimerSignalementPrive,
  territoireOrganisation,
  type AnnoncesOrg,
  type MonOrganisation,
  type Publication,
  type SignalementPrive,
} from "@/lib/org-client";
import { heureNoumea } from "@/lib/org-tableau";
import { demoPro } from "@/lib/demo";
import { lignesDemo } from "@/lib/org-demo";
import { fetchNearby } from "@/lib/reports-api";
import {
  dansTerritoire,
  libelleTerritoire,
  SOURCE_LIMITES,
  territoireARappeler,
  type Territoire,
} from "@/lib/territoire";
import { REPORT_TYPE_LABELS, type Report } from "@/lib/types";
import { OrgCarte, OrgEntete } from "../OrgEntete";
import { FormulaireSignalement } from "./FormulaireSignalement";
import { estOnglet, MenuLateral, ONGLETS, OngletsTelephone, type DefOnglet, type Onglet } from "./MenuOrg";
import { OngletLignes } from "./OngletLignes";
import { OngletMembres } from "./OngletMembres";
import { OngletPublic, type DemandePublication } from "./OngletPublic";
import { OngletReglages } from "./OngletReglages";
import { OngletSituation } from "./OngletSituation";
import { OngletTableau } from "./OngletTableau";

/** Rechargement des points publics, publications et annonces (écran affiché seulement). */
const RAFRAICHIR_MS = 60_000;

const COULEUR_STATUT: Record<StatutSignalement, string> = {
  ouvert: "border-danger/50 text-danger",
  en_cours: "border-ochre/50 text-ochre",
  resolu: "border-lagoon/50 text-lagoon",
};

/**
 * Espace d'une organisation. Thème clair et, dès 960 px, menu à gauche
 * (maquettes « B » et « C » choisies par Patrice le 10/12/2026) ; onglets
 * sur téléphone. Tableau de bord (chiffres réels, carte, à vérifier,
 * publiés) et Point de situation (imprimable) ; carte des trois sources
 * (citoyens, officiels « Vérifié », privés) et signalements privés (étape
 * 2b) ; Membres et Réglages (2c) ; Publier (3a). L'onglet ouvert est dans
 * l'adresse (#situation…). La base ne montre l'organisation qu'à ses
 * membres, et décide de chaque écriture (l'écran ne fait que masquer).
 */
export default function EspaceOrganisationPage() {
  const router = useRouter();
  const params = useParams<{ slug: string }>();
  const slug = typeof params?.slug === "string" ? params.slug : "";
  const [moi, setMoi] = useState<string | null>(null);
  const [org, setOrg] = useState<MonOrganisation | null | undefined>(undefined);
  const [erreur, setErreur] = useState<string | null>(null);
  const [onglet, setOngletEtat] = useState<Onglet>("tableau");
  const [publics, setPublics] = useState<Report[]>([]);
  const [erreurPublics, setErreurPublics] = useState(false);
  const [prives, setPrives] = useState<SignalementPrive[] | null>(null);
  const [visibles, setVisibles] = useState<Record<SourceCarte, boolean>>({ citoyen: true, officiel: true, prive: true });
  const [selection, setSelection] = useState<PointCarte | null>(null);
  const [formulaire, setFormulaire] = useState(false);
  const [actionEnCours, setActionEnCours] = useState<string | null>(null);
  const [erreurAction, setErreurAction] = useState<string | null>(null);
  const [version, setVersion] = useState(0);
  // Territoire officiel (étape 2d) : undefined = chargement, null = aucun.
  const [territoire, setTerritoire] = useState<Territoire | null | undefined>(undefined);
  const [seulementTerritoire, setSeulementTerritoire] = useState(true);
  const [publications, setPublications] = useState<Publication[] | null>(null);
  const [annonces, setAnnonces] = useState<AnnoncesOrg | null>(null);
  const [majA, setMajA] = useState<Date | null>(null);
  const [demande, setDemande] = useState<DemandePublication | null>(null);
  const numeroDemande = useRef(0);
  // Démonstration de l'espace Pro (lib/org-demo.ts) : faux au premier rendu, comme le serveur.
  const [demo, setDemo] = useState(false);
  useEffect(() => setDemo(demoPro()), []);

  // Onglet dans l'adresse : /org/paita#situation s'ouvre sur le point de situation.
  useEffect(() => {
    const h = window.location.hash.replace("#", "");
    if (estOnglet(h)) setOngletEtat(h);
  }, []);
  const setOnglet = useCallback((o: Onglet) => {
    setOngletEtat(o);
    try {
      window.history.replaceState(window.history.state, "", `#${o}`);
    } catch {
      // Adresse inchangée : sans importance.
    }
    window.scrollTo({ top: 0 });
  }, []);
  // Menu, onglets et liens du tableau : sans formulaire de publication ouvert d'office.
  const allerA = useCallback(
    (o: Onglet) => {
      setDemande(null);
      setOnglet(o);
    },
    [setOnglet],
  );

  useEffect(() => {
    let actif = true;
    (async () => {
      const compte = await compteConnecte();
      if (!compte) {
        router.replace(`/org/connexion?suite=/org/${encodeURIComponent(slug)}`);
        return;
      }
      setMoi(compte.id);
      try {
        const o = await monOrganisation(slug, compte.id);
        if (actif) setOrg(o);
      } catch (e) {
        if (actif) setErreur(messageErreurOrg(e, "Impossible de charger l'organisation. Vérifiez la connexion."));
      }
    })();
    return () => {
      actif = false;
    };
  }, [router, slug, version]);

  const chargerPrives = useCallback(async (orgId: string) => {
    try {
      setPrives(await signalementsPrives(orgId));
    } catch (e) {
      setErreurAction(messageErreurOrg(e, "Impossible de charger les signalements privés."));
      setPrives([]);
    }
  }, []);

  const orgId = org?.id;
  const aTerritoire = Boolean(org?.commune_code || org?.province);
  useEffect(() => {
    if (!orgId) return;
    if (!aTerritoire) {
      setTerritoire(null);
    } else {
      // Contour indisponible (connexion) : la carte reste sur toute la Calédonie.
      territoireOrganisation(orgId)
        .then(setTerritoire)
        .catch(() => setTerritoire(null));
    }
  }, [orgId, aTerritoire]);

  // Points publics de toute la Calédonie (même lecture que la carte publique).
  const chargerPublics = useCallback(() => {
    fetchNearby(null, 0)
      .then((r) => {
        setPublics(r);
        setErreurPublics(false);
        setMajA(new Date());
      })
      .catch(() => setErreurPublics(true));
  }, []);

  // Points publiés et annonces de l'espace (tableau de bord, point de situation).
  const chargerPubliees = useCallback(async (id: string) => {
    const [p, a] = await Promise.allSettled([publicationsOrg(id), annoncesOrg(id)]);
    if (p.status === "fulfilled") setPublications(p.value);
    else setPublications((l) => l ?? []);
    if (a.status === "fulfilled") setAnnonces(a.value);
  }, []);

  useEffect(() => {
    if (!orgId) return;
    chargerPrives(orgId);
    chargerPublics();
    if (aTerritoire) chargerPubliees(orgId);
  }, [orgId, aTerritoire, chargerPrives, chargerPublics, chargerPubliees]);

  // Mise à jour toutes les minutes, seulement quand l'écran est affiché
  // (sobriété) ; tout de suite en revenant sur l'onglet du navigateur.
  useEffect(() => {
    if (!orgId) return;
    const rafraichir = () => {
      if (document.visibilityState !== "visible") return;
      chargerPublics();
      if (aTerritoire) chargerPubliees(orgId);
    };
    const minuterie = window.setInterval(rafraichir, RAFRAICHIR_MS);
    document.addEventListener("visibilitychange", rafraichir);
    return () => {
      window.clearInterval(minuterie);
      document.removeEventListener("visibilitychange", rafraichir);
    };
  }, [orgId, aTerritoire, chargerPublics, chargerPubliees]);

  // Points publics de la zone de l'espace (son territoire ; sinon toute la
  // Calédonie) : tableau de bord et point de situation.
  const publicsZone = useMemo(
    () => (territoire ? publics.filter((r) => dansTerritoire(r.lat, r.lng, territoire.geo)) : publics),
    [publics, territoire],
  );

  const points = useMemo<PointCarte[]>(() => {
    const p: PointCarte[] = publics.map((r) => ({
      id: `pub-${r.id}`,
      source: sourcePublique(r.officialSource),
      type: r.type,
      lat: r.lat,
      lng: r.lng,
    }));
    for (const s of prives ?? []) {
      if (s.statut !== "resolu") p.push({ id: `prv-${s.id}`, source: "prive", type: s.type, lat: s.lat, lng: s.lng });
    }
    // « Dans ma commune » : seulement les points du territoire (avec une marge
    // pour les routes de bord de mer, les tracés étant simplifiés).
    if (territoire && seulementTerritoire) return p.filter((x) => dansTerritoire(x.lat, x.lng, territoire.geo));
    return p;
  }, [publics, prives, territoire, seulementTerritoire]);

  const compte = useMemo(() => {
    const c: Record<SourceCarte, number> = { citoyen: 0, officiel: 0, prive: 0 };
    for (const p of points) c[p.source] += 1;
    return c;
  }, [points]);

  async function changerStatut(s: SignalementPrive, statut: StatutSignalement) {
    if (!org || s.statut === statut) return;
    setActionEnCours(s.id);
    setErreurAction(null);
    try {
      await changerStatutSignalement(s.id, statut);
      await chargerPrives(org.id);
    } catch (e) {
      setErreurAction(messageErreurOrg(e, "Modification impossible. Réessayez."));
    } finally {
      setActionEnCours(null);
    }
  }

  async function supprimer(s: SignalementPrive) {
    if (!org) return;
    if (!window.confirm("Supprimer définitivement ce signalement privé ?")) return;
    setActionEnCours(s.id);
    setErreurAction(null);
    try {
      await supprimerSignalementPrive(s.id);
      if (selection?.id === `prv-${s.id}`) setSelection(null);
      await chargerPrives(org.id);
    } catch (e) {
      setErreurAction(messageErreurOrg(e, "Suppression impossible. Réessayez."));
    } finally {
      setActionEnCours(null);
    }
  }

  if (erreur || org === undefined || org === null) {
    return (
      <main className="min-h-[100dvh] pb-10">
        <OrgEntete />
        <OrgCarte>
          {erreur && (
            <p className="text-[14px] text-danger" role="alert">
              {erreur}
            </p>
          )}
          {!erreur && org === undefined && <p className="text-[14.5px] text-mist-dim">Chargement…</p>}
          {org === null && (
            <>
              <h1 className="font-display text-[20px] font-bold">Espace introuvable</h1>
              <p className="mt-2 text-[14.5px] leading-relaxed text-mist-dim">
                Cette organisation n&apos;existe pas, ou vous n&apos;en êtes pas membre.{" "}
                <Link href="/org" className="text-lagoon underline">
                  Mes organisations
                </Link>
              </p>
            </>
          )}
        </OrgCarte>
      </main>
    );
  }

  const ecriture = peutEcrireSignalement(org.role, org.statut);
  const publier = peutPublier(org.role, org.statut, aTerritoire);
  const nbPrivesOuverts = (prives ?? []).filter((s) => s.statut !== "resolu").length;
  const nbAVerifier = publicsZone.filter((r) => !r.officialSource?.trim()).length;
  const detailPublic = selection && selection.source !== "prive" ? publics.find((r) => `pub-${r.id}` === selection.id) : null;
  const detailPrive = selection?.source === "prive" ? (prives ?? []).find((s) => `prv-${s.id}` === selection.id) : null;
  const lignes = lignesDemo(org.id);
  const transporteur = org.categorie === "transporteur";
  // Onglets de cet espace : « Lignes » seulement avec des lignes (démo SMTI) ;
  // « Publier » caché dans une démo sans territoire ; transporteur : les
  // signalements privés sont les remontées des chauffeurs.
  const onglets: DefOnglet[] = ONGLETS.filter(
    (o) => (o.id !== "lignes" || lignes.length > 0) && (o.id !== "public" || !demo || aTerritoire),
  ).map((o) =>
    o.id === "prives" && transporteur
      ? { ...o, label: "Remontées des chauffeurs", menu: "Remontées terrain", court: "Remontées" }
      : o,
  );
  const titreOnglet = onglets.find((o) => o.id === onglet)?.label ?? "";
  const rappelTerritoire = territoire && territoireARappeler(org.nom, territoire) ? libelleTerritoire(territoire) : null;
  const badges = { tableau: nbAVerifier, prives: prives ? nbPrivesOuverts : 0 };
  const large = onglet === "tableau" || onglet === "situation" || onglet === "carte" || onglet === "lignes";

  // « Vérifier et publier » (tableau de bord) : formulaire de publication
  // pré-rempli ; « + Publier un point » (en-tête) : formulaire vide.
  function demanderPublication(r?: Report) {
    numeroDemande.current += 1;
    setDemande({
      numero: numeroDemande.current,
      initial: r ? { type: r.type, lat: r.lat, lng: r.lng, lieu: r.place ?? null } : null,
    });
    setOnglet("public");
  }

  return (
    <div className="lg:flex lg:min-h-screen">
      <MenuLateral
        nom={org.nom}
        sousTitre={`${libelleCategorie(org.categorie)}${rappelTerritoire ? ` · ${rappelTerritoire}` : ""}`}
        onglet={onglet}
        onOnglet={allerA}
        badges={badges}
        liste={onglets}
      />
      <main className="min-w-0 flex-1 pb-12">
        <div className="lg:hidden print:hidden">
          <OrgEntete
            droite={
              <Link href="/org" className="flex min-h-[44px] items-center px-2 text-[13px] text-mist-dim underline">
                Mes organisations
              </Link>
            }
          />
        </div>

        {/* En-tête de l'ordinateur (maquette « B ») */}
        <header className="sticky top-0 z-20 hidden min-h-[68px] items-center gap-4 border-b border-line bg-panel/95 px-6 py-2 backdrop-blur lg:flex print:hidden">
          <div className="min-w-0">
            <p className="truncate text-[12.5px] text-mist-dim">
              {org.nom} › {titreOnglet}
            </p>
            <h1 className="truncate font-display text-[21px] font-bold leading-tight">{titreOnglet}</h1>
          </div>
          {majA && large && (
            <span className="inline-flex shrink-0 items-center gap-2 rounded-full bg-lagoon/10 px-3 py-1 text-[13px] font-semibold text-lagoon">
              <span aria-hidden className="h-2 w-2 rounded-full bg-lagoon" />
              Mis à jour à {heureNoumea(majA)}
            </span>
          )}
          {demo && (
            <Link
              href="/"
              className="ml-auto flex min-h-[44px] shrink-0 items-center rounded-lg border border-line px-4 text-[14px] font-semibold text-mist"
            >
              Voir côté habitants
            </Link>
          )}
          {publier && onglet !== "public" && (
            <button
              type="button"
              onClick={() => demanderPublication()}
              className={`${demo ? "" : "ml-auto "}min-h-[44px] shrink-0 rounded-lg bg-primary px-4 text-[14px] font-semibold text-white active:bg-primary-strong`}
            >
              + Publier un point
            </button>
          )}
        </header>

        <div className="mx-4 max-w-[48rem] lg:mx-0 lg:max-w-none lg:px-6 lg:py-5">
          <div className="lg:hidden print:hidden">
            <h1 className="font-display text-[22px] font-bold leading-tight">{org.nom}</h1>
            <p className="mt-0.5 text-[13.5px] text-mist-dim">
              {ligneRole(org.categorie, org.role)}
              {rappelTerritoire ? ` · ${rappelTerritoire}` : ""}
            </p>
          </div>
          {org.statut === "suspendu" && (
            <p className="mt-3 rounded-lg border border-ochre/40 bg-ochre/10 px-3 py-2 text-[14px] text-ochre lg:mt-0 lg:mb-4">
              Espace suspendu : consultation seulement. Contactez l&apos;équipe Vigie NC.
            </p>
          )}

          <OngletsTelephone onglet={onglet} onOnglet={allerA} badges={badges} liste={onglets} />
          {demo && (
            <Link
              href="/"
              className="mt-2 flex min-h-[44px] items-center justify-center rounded-xl border border-line bg-panel text-[14px] font-semibold text-mist lg:hidden print:hidden"
            >
              Voir côté habitants (carte publique de la démo)
            </Link>
          )}

          {erreurAction && (
            <p className="mt-3 text-[14px] text-danger" role="alert">
              {erreurAction}
            </p>
          )}

          <div className={large ? "lg:max-w-[100rem]" : "lg:max-w-[52rem]"}>
        {onglet === "tableau" && (
          <OngletTableau
            nomOrg={org.nom}
            territoire={territoire}
            aTerritoire={aTerritoire}
            points={publicsZone}
            prives={prives}
            publications={publications}
            annonces={annonces}
            publier={publier}
            erreurPublics={erreurPublics}
            onVerifier={demanderPublication}
            onOnglet={allerA}
            transporteur={transporteur}
          />
        )}

        {onglet === "lignes" && lignes.length > 0 && <OngletLignes lignes={lignes} points={publics} prives={prives} />}

        {onglet === "situation" && (
          <OngletSituation
            nomOrg={org.nom}
            territoire={territoire}
            aTerritoire={aTerritoire}
            points={publicsZone}
            publications={publications}
            annonces={annonces}
            majA={majA}
            erreurPublics={erreurPublics}
          />
        )}

        {onglet === "carte" && (
          <section className="mt-3">
            {territoire && (
              <div className="mb-2 grid grid-cols-2 gap-1.5" role="group" aria-label="Étendue de la carte">
                {(
                  [
                    [true, territoire.genre === "commune" ? "Dans ma commune" : "Dans ma province"],
                    [false, "Toute la Calédonie"],
                  ] as [boolean, string][]
                ).map(([valeur, label]) => (
                  <button
                    key={label}
                    type="button"
                    aria-pressed={seulementTerritoire === valeur}
                    onClick={() => {
                      setSeulementTerritoire(valeur);
                      setSelection(null);
                    }}
                    className={`min-h-[44px] rounded-xl border px-2 text-[13.5px] font-semibold ${
                      seulementTerritoire === valeur
                        ? "border-lagoon bg-lagoon/10 text-mist"
                        : "border-line bg-panel text-mist-dim"
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            )}
            <div className="flex flex-wrap gap-2" aria-label="Sources affichées">
              {SOURCES_CARTE.map((s) => (
                <button
                  key={s.id}
                  type="button"
                  aria-pressed={visibles[s.id]}
                  title={s.aide}
                  onClick={() => setVisibles((v) => ({ ...v, [s.id]: !v[s.id] }))}
                  className={`flex min-h-[44px] items-center gap-1.5 rounded-full border px-3 text-[13.5px] ${
                    visibles[s.id] ? "border-lagoon/60 bg-panel text-mist" : "border-line bg-panel text-mist-dim opacity-60"
                  }`}
                >
                  <FormeSource source={s.id} />
                  {s.label} ({compte[s.id]})
                </button>
              ))}
            </div>
            <div className="relative mt-3 h-[58vh] min-h-[320px] overflow-hidden rounded-xl border border-line lg:h-[calc(100vh-250px)]">
              <CarteOrganisation
                points={points}
                visibles={visibles}
                selection={selection?.id ?? null}
                onSelection={setSelection}
                contour={territoire === undefined ? undefined : (territoire?.geo ?? null)}
              />
            </div>
            {territoire && <p className="mt-1 text-[12px] text-mist-dim">{SOURCE_LIMITES}</p>}
            {erreurPublics && (
              <p className="mt-2 text-[13.5px] text-mist-dim">
                Points publics indisponibles pour le moment (connexion ?). Vos signalements privés restent affichés.
              </p>
            )}

            {detailPublic && (
              <div className="mt-3 flex gap-3 rounded-xl border border-line bg-panel px-3 py-3">
                <TypeTile type={detailPublic.type} size={40} />
                <div className="min-w-0 flex-1">
                  <p className="font-display font-semibold">{detailPublic.label}</p>
                  {detailPublic.place && <p className="text-[14px]">{detailPublic.place}</p>}
                  <p className="mt-0.5 text-[13px] text-mist-dim">
                    {detailPublic.officialSource ? (
                      <span className="text-ochre">Vérifié · {detailPublic.officialSource}</span>
                    ) : (
                      <>Signalement citoyen · {detailPublic.confirmations} confirmation(s)</>
                    )}{" "}
                    · {formatAge(detailPublic.createdAt)}
                  </p>
                  {detailPublic.description && <p className="mt-1 text-[14px] leading-relaxed">{detailPublic.description}</p>}
                </div>
              </div>
            )}
            {detailPrive && (
              <div className="mt-3 flex gap-3 rounded-xl border border-line bg-panel px-3 py-3">
                <TypeTile type={detailPrive.type} size={40} />
                <div className="min-w-0 flex-1">
                  <p className="font-display font-semibold">
                    {REPORT_TYPE_LABELS[detailPrive.type]} <span className="text-[13px] text-mist-dim">· privé</span>
                  </p>
                  {detailPrive.lieu && <p className="text-[14px]">{detailPrive.lieu}</p>}
                  <p className="mt-0.5 text-[13px] text-mist-dim">
                    {libelleStatut(detailPrive.statut)} · {formatAge(detailPrive.created_at)}
                  </p>
                  {detailPrive.description && <p className="mt-1 text-[14px] leading-relaxed">{detailPrive.description}</p>}
                </div>
              </div>
            )}
            {!selection && (
              <p className="mt-2 text-[13px] text-mist-dim">
                Touchez un point pour voir le détail. Les signalements privés résolus ne sont plus sur la carte.
              </p>
            )}
          </section>
        )}

        {onglet === "prives" && (
          <section className="mt-3">
            {ecriture && !formulaire && (
              <PrimaryButton className="min-h-[48px]" onClick={() => setFormulaire(true)}>
                Nouveau signalement privé
              </PrimaryButton>
            )}
            {formulaire && (
              <FormulaireSignalement
                orgId={org.id}
                onAnnuler={() => setFormulaire(false)}
                onCree={(s) => {
                  setFormulaire(false);
                  setPrives((l) => [s, ...(l ?? [])]);
                }}
              />
            )}

            {prives === null && <p className="mt-4 text-[14.5px] text-mist-dim">Chargement…</p>}
            {prives && prives.length === 0 && !formulaire && (
              <p className="mt-4 text-[14.5px] leading-relaxed text-mist-dim">
                Aucun signalement privé pour l&apos;instant.
                {ecriture
                  ? " Notez ici ce que votre équipe doit suivre (chantier, nid-de-poule, arbre tombé…) : seuls vos membres le voient."
                  : " Votre rôle (lecteur) permet de les consulter, pas d'en créer."}
              </p>
            )}

            {prives && prives.length > 0 && (
              <ul className="mt-4 space-y-2">
                {prives.map((s) => {
                  const supprimable = peutSupprimerSignalement(org.role, org.statut, s.created_by === moi);
                  return (
                    <li key={s.id} className="rounded-xl border border-line bg-panel px-3 py-3">
                      <div className="flex gap-3">
                        <TypeTile type={s.type} size={36} />
                        <div className="min-w-0 flex-1">
                          <div className="flex items-start justify-between gap-2">
                            <p className="font-display font-semibold leading-tight">{REPORT_TYPE_LABELS[s.type]}</p>
                            <span
                              className={`shrink-0 rounded-full border px-2 py-0.5 text-[12px] font-semibold ${COULEUR_STATUT[s.statut]}`}
                            >
                              {libelleStatut(s.statut)}
                            </span>
                          </div>
                          {s.lieu && <p className="text-[14px]">{s.lieu}</p>}
                          <p className="text-[12.5px] text-mist-dim">
                            {formatAge(s.created_at)}
                            {s.created_by === moi && " · par vous"}
                          </p>
                          {s.description && <p className="mt-1 text-[14px] leading-relaxed">{s.description}</p>}
                        </div>
                      </div>
                      {(ecriture || supprimable) && (
                        <div className="mt-3 flex flex-wrap items-center gap-2">
                          {ecriture &&
                            STATUTS_SIGNALEMENT.map((st) => (
                              <button
                                key={st.id}
                                type="button"
                                disabled={actionEnCours === s.id || s.statut === st.id}
                                aria-pressed={s.statut === st.id}
                                onClick={() => changerStatut(s, st.id)}
                                className={`min-h-[44px] rounded-lg border px-3 text-[13.5px] disabled:opacity-100 ${
                                  s.statut === st.id ? "border-lagoon bg-lagoon/10 text-mist" : "border-line text-mist-dim"
                                }`}
                              >
                                {st.label}
                              </button>
                            ))}
                          {supprimable && (
                            <button
                              type="button"
                              disabled={actionEnCours === s.id}
                              onClick={() => supprimer(s)}
                              className="ml-auto min-h-[44px] px-2 text-[13.5px] text-danger underline disabled:opacity-50"
                            >
                              Supprimer
                            </button>
                          )}
                        </div>
                      )}
                    </li>
                  );
                })}
              </ul>
            )}
          </section>
        )}

        {onglet === "public" && (
          <OngletPublic
            org={org}
            territoire={territoire}
            demande={demande}
            onCarteChange={() => {
              chargerPublics();
              chargerPubliees(org.id);
            }}
          />
        )}
        {onglet === "membres" && <OngletMembres org={org} onMonRoleChange={() => setVersion((v) => v + 1)} />}
        {onglet === "reglages" && <OngletReglages org={org} territoire={territoire} onModifie={() => setVersion((v) => v + 1)} />}
          </div>
        </div>
      </main>
    </div>
  );
}

