"use client";

import { useMemo, useState } from "react";
import { CarteOrganisation, type PointCarte } from "@/components/CarteOrganisation";
import { couleurSur } from "@/lib/contraste";
import { sourcePublique } from "@/lib/org";
import type { AnnoncesOrg, Publication } from "@/lib/org-client";
import {
  categorie,
  compterParCategorie,
  dateLongue,
  depuis,
  detailSignalements,
  estVerifie,
  heureEnLettres,
  journalDuJour,
  numeroter,
  resumeSituation,
  statutPoint,
  titreSituation,
  trierParGravite,
} from "@/lib/org-tableau";
import { SOURCE_LIMITES, type Territoire } from "@/lib/territoire";
import { CATEGORY_HEX, REPORT_TYPE_LABELS, type Report } from "@/lib/types";

const LISTE_MAX = 10;
const VISIBLES = { citoyen: true, officiel: true, prive: false } as const;

function finChantier(fin: string | null | undefined): string {
  if (!fin) return "";
  const d = new Date(`${fin}T12:00:00`);
  return ` · jusqu'au ${d.toLocaleDateString("fr-FR", { day: "numeric", month: "long" })}`;
}

/**
 * Point de situation (maquette « C », choisie par Patrice le 10/12/2026) :
 * ce qui est signalé dans le territoire, du plus grave au moins grave, à
 * lire d'un coup d'œil, à imprimer ou à enregistrer en PDF pour le maire.
 * Seulement les points PUBLICS (habitants et « Vérifié ») : les signalements
 * privés de l'espace n'y sont pas. Jamais « route libre » ni « calme » :
 * sans rien de signalé, il dit « Rien de signalé » (lib/org-tableau.ts).
 */
export function OngletSituation({
  nomOrg,
  territoire,
  aTerritoire,
  points,
  publications,
  annonces,
  majA,
  erreurPublics,
}: {
  nomOrg: string;
  territoire: Territoire | null | undefined;
  aTerritoire: boolean;
  points: Report[];
  publications: Publication[] | null;
  annonces: AnnoncesOrg | null;
  majA: Date | null;
  erreurPublics: boolean;
}) {
  const [selection, setSelection] = useState<PointCarte | null>(null);
  const zone = territoire ? { genre: territoire.genre, nom: territoire.nom } : null;
  const maintenant = majA ?? new Date();
  const tries = useMemo(() => trierParGravite(points), [points]);
  const liste = useMemo(() => tries.slice(0, LISTE_MAX), [tries]);
  const numeros = useMemo(() => numeroter(liste), [liste]);
  const comptes = compterParCategorie(points);
  const verifies = points.filter(estVerifie).length;
  const journal = journalDuJour(publications ?? [], annonces?.annonces ?? [], maintenant);

  const pointsCarte = useMemo<PointCarte[]>(
    () =>
      liste.map((r) => ({
        id: r.id,
        source: sourcePublique(r.officialSource),
        type: r.type,
        lat: r.lat,
        lng: r.lng,
      })),
    [liste],
  );

  return (
    <section className="mt-3 lg:mt-0">
      <div className="flex flex-wrap items-center gap-2 print:hidden">
        <button
          type="button"
          onClick={() => window.print()}
          className="flex min-h-[44px] items-center gap-2 rounded-lg bg-mist px-4 text-[14px] font-semibold text-void"
        >
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" aria-hidden>
            <path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z" />
            <path d="M14 3v5h5M9 14h6M9 17h4" />
          </svg>
          Imprimer ou enregistrer en PDF
        </button>
        <p className="text-[13px] text-mist-dim">Pour le maire, les élus ou la presse. Mis à jour toutes les minutes.</p>
      </div>

      <div className="mt-4 grid gap-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,560px)] lg:gap-10 print:block">
        <article className="min-w-0">
          <p className="text-[12.5px] font-semibold uppercase tracking-[0.06em] text-lagoon">
            {dateLongue(maintenant)} · point de {heureEnLettres(maintenant)}
          </p>
          <h2 className="mt-1.5 font-display text-[28px] font-bold leading-[1.1] lg:text-[40px]">
            {titreSituation(zone, maintenant)}
          </h2>
          <p className="mt-3 text-[16px] leading-relaxed text-mist lg:text-[17px]">
            {erreurPublics
              ? "Les signalements n'ont pas pu être chargés (connexion ?). Réessayez dans un instant."
              : resumeSituation({ comptes, verifies, genre: zone?.genre ?? null })}
          </p>

          <div className="mt-5 grid grid-cols-2 overflow-hidden rounded-xl border border-line bg-panel sm:grid-cols-4">
            {(
              [
                [comptes.danger, comptes.danger > 1 ? "dangers" : "danger", "text-danger"],
                [comptes.perturbation, comptes.perturbation > 1 ? "perturbations" : "perturbation", "text-warn"],
                [comptes.meteo, comptes.meteo > 1 ? "infos météo" : "info météo", "text-info"],
                [verifies, verifies > 1 ? "vérifiés" : "vérifié", "text-lagoon"],
              ] as [number, string, string][]
            ).map(([n, libelle, couleur], i) => (
              <div key={libelle} className={`px-4 py-3 ${i > 0 ? "border-l border-line" : ""} ${i === 2 ? "max-sm:border-l-0 max-sm:border-t" : ""} ${i === 3 ? "max-sm:border-t" : ""}`}>
                <p className={`font-display text-[26px] font-bold leading-tight ${n ? couleur : "text-mist-dim"}`}>{n}</p>
                <p className="text-[13px] text-mist-dim">{libelle}</p>
              </div>
            ))}
          </div>

          <div className="mt-6 flex items-baseline justify-between gap-3">
            <h2 className="font-display text-[16px] font-semibold">Point par point</h2>
            <span className="text-[13px] text-mist-dim">du plus grave au moins grave</span>
          </div>
          {liste.length === 0 && !erreurPublics && (
            <p className="mt-2 border-t border-line pt-3 text-[14.5px] text-mist-dim">Rien de signalé pour le moment.</p>
          )}
          <ol className="mt-2">
            {liste.map((r, i) => {
              const s = statutPoint(r);
              const couleur = CATEGORY_HEX[categorie(r.type)];
              const actif = selection?.id === r.id;
              return (
                <li key={r.id} className={`flex gap-3.5 border-t border-line py-3 ${actif ? "bg-lagoon/5" : ""}`}>
                  <span
                    aria-hidden
                    className="mt-0.5 flex h-7 w-7 shrink-0 items-center justify-center rounded-full text-[13px] font-bold"
                    style={{
                      background: couleur,
                      color: couleurSur(couleur),
                      boxShadow: s.verifie ? "0 0 0 2.5px #167F78" : undefined,
                    }}
                  >
                    {i + 1}
                  </span>
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-start justify-between gap-x-3 gap-y-1">
                      <p className="text-[15px] font-semibold leading-snug">
                        <span className="sr-only">{i + 1}. </span>
                        {REPORT_TYPE_LABELS[r.type]}
                        {r.place ? ` · ${r.place}` : ""}
                      </p>
                      <span
                        className={`rounded-md px-2 py-0.5 text-[12.5px] font-semibold ${
                          s.verifie ? "bg-lagoon/10 text-lagoon" : "bg-ochre/10 text-ochre"
                        }`}
                      >
                        {s.verifie ? s.libelle : "À vérifier"}
                      </span>
                    </div>
                    <p className="mt-0.5 text-[13.5px] leading-relaxed text-mist-dim">
                      {depuis(r.createdAt, maintenant)}
                      {s.verifie ? finChantier(r.endDate) : ` · ${detailSignalements(r)}`}
                      {r.description ? ` · « ${r.description} »` : ""}
                    </p>
                  </div>
                </li>
              );
            })}
          </ol>
          {tries.length > LISTE_MAX && (
            <p className="border-t border-line pt-3 text-[13.5px] text-mist-dim">
              Et {tries.length - LISTE_MAX} autre{tries.length - LISTE_MAX > 1 ? "s" : ""} point
              {tries.length - LISTE_MAX > 1 ? "s" : ""}, moins graves, sur la carte de l&apos;espace.
            </p>
          )}
        </article>

        <aside className="min-w-0 space-y-4 print:mt-6 print:break-inside-avoid">
          <figure className="m-0 overflow-hidden rounded-xl border border-line bg-panel">
            <div className="relative h-[340px] lg:h-[470px] print:h-[380px]">
              <CarteOrganisation
                points={pointsCarte}
                visibles={VISIBLES}
                selection={selection?.id ?? null}
                onSelection={setSelection}
                contour={territoire === undefined ? undefined : (territoire?.geo ?? null)}
                numeros={numeros}
              />
            </div>
            <figcaption className="flex flex-wrap gap-x-4 gap-y-1 border-t border-line px-4 py-2.5 text-[12.5px] text-mist-dim">
              {(["danger", "perturbation", "meteo"] as const).map((c) => (
                <span key={c} className="inline-flex items-center gap-1.5">
                  <span aria-hidden className="h-2.5 w-2.5 rounded-full" style={{ background: CATEGORY_HEX[c] }} />
                  {c === "danger" ? "Danger" : c === "perturbation" ? "Perturbation" : "Météo"}
                </span>
              ))}
              <span className="inline-flex items-center gap-1.5">
                <span aria-hidden className="h-3 w-3 rounded-full border-[2.5px] border-[#167F78]" />
                Vérifié
              </span>
              {territoire && <span className="w-full">{SOURCE_LIMITES} · © OpenStreetMap</span>}
            </figcaption>
          </figure>

          {aTerritoire && (
            <div className="rounded-xl border border-line bg-panel px-4 py-3.5">
              <h2 className="font-display text-[16px] font-semibold">Ce que {nomOrg} a fait aujourd&apos;hui</h2>
              {publications === null || annonces === null ? (
                <p className="mt-2 text-[14px] text-mist-dim">Chargement…</p>
              ) : journal.length === 0 ? (
                <p className="mt-2 text-[14px] text-mist-dim">Rien de publié aujourd&apos;hui pour les habitants.</p>
              ) : (
                <ul className="mt-2 space-y-1.5">
                  {journal.map((e, i) => (
                    <li key={i} className="grid grid-cols-[3.25rem_minmax(0,1fr)] text-[14px] leading-snug">
                      <span className="font-display font-semibold text-lagoon">{e.heure}</span>
                      <span>{e.texte}</span>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
        </aside>
      </div>

      <p className="mt-6 border-t border-line pt-3 text-[12.5px] leading-relaxed text-mist-dim">
        Point établi automatiquement à partir des signalements des habitants (non vérifiés, sauf mention « Vérifié ») et
        des publications officielles, sur Vigie NC (vigie-nc.com).
      </p>
    </section>
  );
}
