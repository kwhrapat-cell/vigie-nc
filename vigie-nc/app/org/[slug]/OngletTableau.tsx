"use client";

import { useMemo, useState } from "react";
import { finAnnonce } from "@/components/AnnonceBanner";
import { CarteOrganisation, type PointCarte } from "@/components/CarteOrganisation";
import { TypeTile } from "@/components/ui";
import { formatAge, formatAgeShort } from "@/lib/geo";
import { sourcePublique } from "@/lib/org";
import type { AnnoncesOrg, Publication, SignalementPrive } from "@/lib/org-client";
import {
  aVerifier,
  attenteMaxMin,
  categorie,
  compterParCategorie,
  detailSignalements,
  dureeCourte,
  heureNoumea,
  jourDe,
  libelleZoneCourte,
  statutPoint,
} from "@/lib/org-tableau";
import { SOURCE_LIMITES, type Territoire } from "@/lib/territoire";
import { ANNONCE_NIVEAU_LABELS, CATEGORY_HEX, REPORT_TYPE_LABELS, type Report } from "@/lib/types";

const VISIBLES = { citoyen: true, officiel: true, prive: true } as const;
const LISTE_MAX = 6;

function finPublication(p: Publication): string {
  if (!p.actif) return "Terminé";
  if (p.fin_annoncee) {
    const d = new Date(`${p.fin_annoncee}T12:00:00`);
    return `jusqu'au ${d.toLocaleDateString("fr-FR", { day: "numeric", month: "short" })}`;
  }
  const h = Math.max(0, Math.round((new Date(p.expires_at).getTime() - Date.now()) / 3_600_000));
  return h <= 1 ? "moins d'1 h" : h < 48 ? `encore ${h} h` : `encore ${Math.round(h / 24)} jours`;
}

function Chiffre({
  titre,
  valeur,
  detail,
  ton = "neutre",
  attention = false,
}: {
  titre: string;
  valeur: string;
  detail?: React.ReactNode;
  ton?: "neutre" | "danger" | "ochre" | "lagoon";
  attention?: boolean;
}) {
  const couleur = { neutre: "text-mist-dim", danger: "text-danger", ochre: "text-ochre", lagoon: "text-lagoon" }[ton];
  return (
    <div className={`rounded-xl border bg-panel px-4 py-3 ${attention ? "border-ochre/50" : "border-line"}`}>
      <p className="text-[13px] text-mist-dim">{titre}</p>
      <p className="mt-0.5 flex flex-wrap items-baseline gap-x-2.5">
        <span className="font-display text-[28px] font-bold leading-tight">{valeur}</span>
        {detail && <span className={`text-[13px] font-semibold ${couleur}`}>{detail}</span>}
      </p>
    </div>
  );
}

/**
 * Tableau de bord de l'espace (maquette « B · Administration claire »,
 * choisie par Patrice le 10/12/2026). Uniquement des chiffres réels : points
 * publics de la zone, signalements privés, publications et annonces de
 * l'espace, téléphones abonnés. Pas de délai moyen de vérification (la base
 * ne le mesure pas encore).
 */
export function OngletTableau({
  nomOrg,
  territoire,
  aTerritoire,
  points,
  prives,
  publications,
  annonces,
  publier,
  erreurPublics,
  onVerifier,
  onOnglet,
  transporteur = false,
}: {
  transporteur?: boolean;
  nomOrg: string;
  territoire: Territoire | null | undefined;
  aTerritoire: boolean;
  points: Report[];
  prives: SignalementPrive[] | null;
  publications: Publication[] | null;
  annonces: AnnoncesOrg | null;
  publier: boolean;
  erreurPublics: boolean;
  onVerifier: (r: Report) => void;
  onOnglet: (o: "carte" | "public" | "prives") => void;
}) {
  const [selection, setSelection] = useState<PointCarte | null>(null);
  const genre = territoire ? territoire.genre : null;
  const zone = libelleZoneCourte(genre);
  const comptes = compterParCategorie(points);
  const enAttente = useMemo(() => aVerifier(points), [points]);
  const attente = attenteMaxMin(points);
  const privesOuverts = (prives ?? []).filter((s) => s.statut !== "resolu");
  const publiees = (publications ?? []).filter((p) => p.actif);
  const aujourdhui = jourDe(new Date());
  const publieesAujourdhui = (publications ?? []).filter((p) => jourDe(p.publie_le) === aujourdhui).length;
  const annonceActive = (annonces?.annonces ?? [])
    .filter((a) => a.actif)
    .sort((a, b) => ({ urgence: 0, vigilance: 1, info: 2 })[a.niveau] - ({ urgence: 0, vigilance: 1, info: 2 })[b.niveau])[0];

  const pointsCarte = useMemo<PointCarte[]>(() => {
    const p: PointCarte[] = points.map((r) => ({
      id: `pub-${r.id}`,
      source: sourcePublique(r.officialSource),
      type: r.type,
      lat: r.lat,
      lng: r.lng,
    }));
    for (const s of prives ?? []) {
      if (s.statut !== "resolu") p.push({ id: `prv-${s.id}`, source: "prive", type: s.type, lat: s.lat, lng: s.lng });
    }
    return p;
  }, [points, prives]);

  const choisi = selection && selection.source !== "prive" ? points.find((r) => `pub-${r.id}` === selection.id) : null;
  const choisiPrive = selection?.source === "prive" ? (prives ?? []).find((s) => `prv-${s.id}` === selection.id) : null;

  return (
    <section className="mt-3 space-y-4 lg:mt-0">
      {annonceActive && (
        <div
          className={`flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border px-4 py-2.5 text-[14px] ${
            annonceActive.niveau === "urgence"
              ? "border-danger/40 bg-danger/5"
              : annonceActive.niveau === "vigilance"
                ? "border-ochre/40 bg-ochre/10"
                : "border-lagoon/30 bg-lagoon/5"
          }`}
        >
          <span className="font-semibold">Annonce « {ANNONCE_NIVEAU_LABELS[annonceActive.niveau]} » en cours</span>
          <span className="min-w-0 flex-1 basis-full text-mist-dim sm:basis-auto sm:truncate">{annonceActive.texte}</span>
          <span className="text-[13px] text-mist-dim">{finAnnonce(annonceActive.expires_at)}</span>
          <button type="button" onClick={() => onOnglet("public")} className="min-h-[44px] font-semibold text-lagoon underline">
            Gérer
          </button>
        </div>
      )}

      {/* Chiffres */}
      <div className={`grid grid-cols-2 gap-3 ${aTerritoire ? "lg:grid-cols-4" : "lg:grid-cols-3"}`}>
        <Chiffre
          titre={`En cours ${zone}`}
          valeur={String(points.length)}
          ton={comptes.danger ? "danger" : "neutre"}
          detail={points.length === 0 ? "Rien de signalé" : comptes.danger ? `dont ${comptes.danger} danger${comptes.danger > 1 ? "s" : ""}` : null}
        />
        <Chiffre
          titre="À vérifier"
          valeur={String(enAttente.length)}
          ton="ochre"
          attention={enAttente.length > 0}
          detail={attente !== null ? `le plus ancien : il y a ${dureeCourte(attente)}` : null}
        />
        {aTerritoire ? (
          <>
            <Chiffre
              titre={`Publiés par ${nomOrg}`}
              valeur={String(publiees.length)}
              ton="lagoon"
              detail={publications ? `${publieesAujourdhui} aujourd'hui` : null}
            />
            <Chiffre
              titre="Téléphones prévenus en cas d'alerte"
              valeur={annonces ? String(annonces.abonnes) : "…"}
              ton="neutre"
              detail={annonces ? "abonnés dans le territoire" : null}
            />
          </>
        ) : (
          <Chiffre
            titre={transporteur ? "Remontées des chauffeurs ouvertes" : "Signalements privés ouverts"}
            valeur={prives ? String(privesOuverts.length) : "…"}
            detail="vus par vos membres seulement"
          />
        )}
      </div>

      <div className="grid gap-4 lg:grid-cols-[minmax(0,1.65fr)_minmax(0,1fr)]">
        {/* Carte */}
        <div className="overflow-hidden rounded-xl border border-line bg-panel">
          <div className="flex min-h-[48px] flex-wrap items-center gap-x-3 gap-y-1 border-b border-line px-4 py-2">
            <h2 className="font-display text-[15.5px] font-semibold">Carte en direct</h2>
            <span className="flex flex-wrap gap-x-3 text-[12.5px] text-mist-dim">
              {(["danger", "perturbation", "meteo"] as const).map((c) => (
                <span key={c} className="inline-flex items-center gap-1.5">
                  <span aria-hidden className="h-2.5 w-2.5 rounded-full" style={{ background: CATEGORY_HEX[c] }} />
                  {c === "danger" ? "Danger" : c === "perturbation" ? "Perturbation" : "Météo"}
                </span>
              ))}
            </span>
            <button
              type="button"
              onClick={() => onOnglet("carte")}
              className="ml-auto min-h-[44px] text-[13.5px] font-semibold text-lagoon underline"
            >
              Agrandir
            </button>
          </div>
          <div className="relative h-[300px] lg:h-[430px]">
            <CarteOrganisation
              points={pointsCarte}
              visibles={VISIBLES}
              selection={selection?.id ?? null}
              onSelection={setSelection}
              contour={territoire === undefined ? undefined : (territoire?.geo ?? null)}
            />
          </div>
          <div className="border-t border-line px-4 py-2 text-[13px] text-mist-dim">
            {choisi ? (
              <span>
                <b className="font-semibold text-mist">
                  {REPORT_TYPE_LABELS[choisi.type]}
                  {choisi.place ? ` · ${choisi.place}` : ""}
                </b>{" "}
                · {statutPoint(choisi).libelle} · {formatAgeShort(choisi.createdAt)}
              </span>
            ) : choisiPrive ? (
              <span>
                <b className="font-semibold text-mist">
                  {REPORT_TYPE_LABELS[choisiPrive.type]}
                  {choisiPrive.lieu ? ` · ${choisiPrive.lieu}` : ""}
                </b>{" "}
                · privé · {formatAgeShort(choisiPrive.created_at)}
              </span>
            ) : (
              <span>
                Rond = habitants, rond cerclé = « Vérifié », losange = privé. Touchez un point pour le détail.
                {territoire ? ` ${SOURCE_LIMITES}.` : ""}
              </span>
            )}
          </div>
        </div>

        {/* À vérifier */}
        <div className="flex flex-col overflow-hidden rounded-xl border border-line bg-panel">
          <div className="flex min-h-[48px] items-center gap-2 border-b border-line px-4">
            <h2 className="font-display text-[15.5px] font-semibold">À vérifier</h2>
            {enAttente.length > 0 && (
              <span className="rounded-md bg-ochre/15 px-1.5 text-[12.5px] font-bold leading-6 text-ochre">{enAttente.length}</span>
            )}
          </div>
          {erreurPublics && (
            <p className="px-4 py-3 text-[13.5px] text-mist-dim">Points publics indisponibles pour le moment (connexion ?).</p>
          )}
          {!erreurPublics && enAttente.length === 0 && (
            <p className="px-4 py-4 text-[14px] leading-relaxed text-mist-dim">
              Rien à vérifier : aucun signalement d&apos;habitant en attente {zone}.
            </p>
          )}
          <ul>
            {enAttente.slice(0, LISTE_MAX).map((r) => {
              const actif = selection?.id === `pub-${r.id}`;
              return (
                <li key={r.id} className={`border-b border-line px-4 py-3 last:border-b-0 ${actif ? "bg-lagoon/5" : ""}`}>
                  <div className="flex gap-3">
                    <TypeTile type={r.type} size={34} />
                    <div className="min-w-0 flex-1">
                      <div className="flex items-start justify-between gap-2">
                        <p className="text-[14px] font-semibold leading-snug">
                          {REPORT_TYPE_LABELS[r.type]}
                          {r.place ? ` · ${r.place}` : ""}
                        </p>
                        <span className="shrink-0 text-[12.5px] text-mist-dim">{formatAgeShort(r.createdAt)}</span>
                      </div>
                      <p className="mt-0.5 line-clamp-2 text-[13px] text-mist-dim">
                        {detailSignalements(r)}
                        {r.description ? ` · « ${r.description} »` : ""}
                      </p>
                      <div className="mt-2 flex flex-wrap gap-2">
                        {publier && (
                          <button
                            type="button"
                            onClick={() => onVerifier(r)}
                            className="min-h-[44px] rounded-lg bg-primary px-3.5 text-[13.5px] font-semibold text-white active:bg-primary-strong"
                          >
                            Vérifier et publier
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() =>
                            setSelection({
                              id: `pub-${r.id}`,
                              source: sourcePublique(r.officialSource),
                              type: r.type,
                              lat: r.lat,
                              lng: r.lng,
                            })
                          }
                          className="min-h-[44px] rounded-lg border border-line px-3 text-[13.5px] text-mist"
                        >
                          <span className="sm:hidden">Voir</span>
                          <span className="hidden sm:inline">Voir sur la carte</span>
                        </button>
                      </div>
                    </div>
                  </div>
                </li>
              );
            })}
          </ul>
          {enAttente.length > LISTE_MAX && (
            <button
              type="button"
              onClick={() => onOnglet("carte")}
              className="min-h-[44px] border-t border-line px-4 text-left text-[13.5px] font-semibold text-lagoon underline"
            >
              Et {enAttente.length - LISTE_MAX} autre{enAttente.length - LISTE_MAX > 1 ? "s" : ""} sur la carte
            </button>
          )}
          {!publier && enAttente.length > 0 && (
            <p className="mt-auto border-t border-line px-4 py-2.5 text-[12.5px] text-mist-dim">
              {aTerritoire
                ? "Votre rôle (lecteur) permet de consulter, pas de publier."
                : "Vérifier et publier est réservé aux espaces de commune ou de province."}
            </p>
          )}
        </div>
      </div>

      {/* Publiés par l'espace */}
      {aTerritoire && (
        <div className="overflow-hidden rounded-xl border border-line bg-panel">
          <div className="flex min-h-[48px] items-center gap-2 border-b border-line px-4">
            <h2 className="font-display text-[15.5px] font-semibold">Publiés par {nomOrg}</h2>
            <span className="hidden text-[12.5px] text-mist-dim sm:inline">en cours ou finis depuis moins de 24 h</span>
            <button
              type="button"
              onClick={() => onOnglet("public")}
              className="ml-auto min-h-[44px] text-[13.5px] font-semibold text-lagoon underline"
            >
              Tout gérer
            </button>
          </div>
          {publications === null && <p className="px-4 py-3 text-[14px] text-mist-dim">Chargement…</p>}
          {publications && publications.length === 0 && (
            <p className="px-4 py-3 text-[14px] text-mist-dim">Aucun point publié en ce moment.</p>
          )}
          {publications && publications.length > 0 && (
            <div className="overflow-x-auto">
              <table className="w-full min-w-[560px] border-collapse text-left text-[13.5px]">
                <thead>
                  <tr className="bg-panel-2 text-[12.5px] text-mist-dim">
                    <th className="px-4 py-2 font-semibold">Point</th>
                    <th className="px-4 py-2 font-semibold">Statut</th>
                    <th className="px-4 py-2 font-semibold">Publié</th>
                    <th className="px-4 py-2 font-semibold">Fin</th>
                  </tr>
                </thead>
                <tbody>
                  {publications.slice(0, 6).map((p) => (
                    <tr key={p.id} className={`border-t border-line ${p.actif ? "" : "text-mist-dim"}`}>
                      <td className="px-4 py-2.5">
                        <span className="inline-flex items-center gap-2.5">
                          <span aria-hidden className="h-2.5 w-2.5 shrink-0 rounded-full" style={{ background: CATEGORY_HEX[categorie(p.type)] }} />
                          <span className="font-semibold">
                            {REPORT_TYPE_LABELS[p.type]}
                            {p.lieu ? ` · ${p.lieu}` : ""}
                          </span>
                        </span>
                      </td>
                      <td className="px-4 py-2.5">
                        {p.actif ? (
                          <span className="rounded-md bg-lagoon/10 px-2 py-0.5 text-[12.5px] font-semibold text-lagoon">
                            Vérifié · {nomOrg}
                          </span>
                        ) : (
                          "Retiré ou fini"
                        )}
                      </td>
                      <td className="px-4 py-2.5 whitespace-nowrap">
                        {jourDe(p.publie_le) === aujourdhui ? heureNoumea(p.publie_le) : formatAge(p.publie_le)}
                      </td>
                      <td className="px-4 py-2.5 whitespace-nowrap">{finPublication(p)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}
    </section>
  );
}
