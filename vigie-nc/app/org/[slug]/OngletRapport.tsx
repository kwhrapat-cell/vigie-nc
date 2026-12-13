"use client";

import { useCallback, useEffect, useState } from "react";
import { PrimaryButton, SecondaryButton } from "@/components/ui";
import { messageErreurOrg, peutPublier, type EtatAbonnement } from "@/lib/org";
import { demanderRapport, rapportsOrg, type MonOrganisation, type RapportOrg } from "@/lib/org-client";
import {
  dateCourte,
  heureCourte,
  libelleNiveau,
  libelleType,
  rapportInclus,
  titreRapport,
  variation,
  type GenreRapport,
} from "@/lib/rapport";
import type { Territoire } from "@/lib/territoire";
import { FormulaireAnnonce } from "./FormulaireAnnonce";

/**
 * Onglet Rapport (décision de Patrice du 13/12/2026, formule Pro, ouvert
 * pendant l'essai) : chaque lundi à 6 h, le rapport de la semaine ; à la
 * demande, un « Point de situation » des 6 dernières heures. Les chiffres
 * viennent de la base, l'IA ne fait que les mettre en phrases.
 */
export function OngletRapport({
  org,
  territoire,
  abonnement,
  lectureSeule,
}: {
  org: MonOrganisation;
  territoire: Territoire | null | undefined;
  abonnement: EtatAbonnement | null | undefined;
  lectureSeule: boolean;
}) {
  const aTerritoire = Boolean(org.commune_code || org.province);
  const inclus = rapportInclus(abonnement?.plan, abonnement?.statut, abonnement?.valide ?? false);
  const demander = peutPublier(org.role, org.statut, aTerritoire) && inclus && !lectureSeule;
  const [liste, setListe] = useState<RapportOrg[] | null>(null);
  const [choisi, setChoisi] = useState<string | null>(null);
  const [occupe, setOccupe] = useState<GenreRapport | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);

  const charger = useCallback(async () => {
    try {
      setListe(await rapportsOrg(org.id));
    } catch (e) {
      setErreur(messageErreurOrg(e, "Impossible de charger les rapports."));
      setListe((l) => l ?? []);
    }
  }, [org.id]);

  useEffect(() => {
    void charger();
  }, [charger]);

  async function lancer(genre: GenreRapport) {
    if (occupe) return;
    setOccupe(genre);
    setErreur(null);
    try {
      await demanderRapport(org.id, genre);
    } catch (e) {
      setErreur(messageErreurOrg(e, "Le rapport n'a pas pu être préparé. Réessayez dans un moment."));
    } finally {
      await charger();
      setChoisi(null);
      setOccupe(null);
    }
  }

  const affiche = liste?.find((r) => r.id === choisi) ?? liste?.[0] ?? null;

  return (
    <section className="mt-3">
      <h2 className="font-display text-[17px] font-semibold">Rapport du territoire</h2>
      <p className="mt-1 text-[14px] text-mist-dim">
        Chaque lundi à 6 h, le point de la semaine sur {territoire ? territoire.nom : "votre territoire"} : ce qui a été
        signalé, les endroits qui reviennent, les dangers en cours et les chantiers. En cas de crise, un point de
        situation des 6 dernières heures, en quelques secondes.
      </p>

      {!aTerritoire && (
        <p className="mt-3 rounded-xl border border-line bg-panel p-3 text-[14px] text-mist-dim">
          Le rapport est réservé aux espaces rattachés à une commune ou une province.
        </p>
      )}
      {aTerritoire && abonnement && !inclus && (
        <p className="mt-3 rounded-xl border border-line bg-panel p-3 text-[14px] text-mist-dim">
          {abonnement.valide
            ? "Le Rapport du territoire fait partie de la formule Pro. Écrivez à l'équipe Vigie NC pour changer de formule. Les rapports déjà faits restent lisibles."
            : "Abonnement terminé : plus de nouveau rapport. Les rapports déjà faits restent lisibles."}
        </p>
      )}

      {demander && (
        <div className="mt-3 space-y-2">
          <PrimaryButton onClick={() => void lancer("situation")} disabled={occupe !== null}>
            {occupe === "situation" ? "L'IA rédige… (30 secondes environ)" : "Point de situation (6 dernières heures)"}
          </PrimaryButton>
          <SecondaryButton onClick={() => void lancer("semaine")} disabled={occupe !== null}>
            {occupe === "semaine" ? "L'IA rédige… (30 secondes environ)" : "Faire le rapport de la semaine maintenant"}
          </SecondaryButton>
        </div>
      )}

      {erreur && (
        <p className="mt-3 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}

      {liste === null && <p className="mt-4 text-[14px] text-mist-dim">Chargement…</p>}
      {liste && liste.length === 0 && (
        <p className="mt-4 text-[14px] text-mist-dim">
          Aucun rapport pour l&apos;instant. {inclus ? "Le premier arrivera lundi à 6 h." : ""}
        </p>
      )}

      {affiche && <VueRapport rapport={affiche} org={org} territoire={territoire} peutAnnoncer={demander} />}

      {liste && liste.length > 1 && (
        <div className="mt-6">
          <h3 className="text-[14px] font-semibold text-mist-dim">Rapports précédents</h3>
          <ul className="mt-2 space-y-1">
            {liste.map((r) => (
              <li key={r.id}>
                <button
                  type="button"
                  onClick={() => setChoisi(r.id)}
                  aria-pressed={affiche?.id === r.id}
                  className={`flex min-h-[44px] w-full items-center justify-between rounded-lg border px-3 text-left text-[14px] ${
                    affiche?.id === r.id ? "border-lagoon bg-lagoon/10" : "border-line bg-panel"
                  }`}
                >
                  <span>{titreRapport(r.genre, r.debut, r.fin)}</span>
                  {r.statut !== "pret" && (
                    <span className="text-[12.5px] text-mist-dim">{r.statut === "echec" ? "chiffres seuls" : "en cours"}</span>
                  )}
                </button>
              </li>
            ))}
          </ul>
        </div>
      )}
    </section>
  );
}

function VueRapport({
  rapport,
  org,
  territoire,
  peutAnnoncer,
}: {
  rapport: RapportOrg;
  org: MonOrganisation;
  territoire: Territoire | null | undefined;
  peutAnnoncer: boolean;
}) {
  const [annonce, setAnnonce] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const d = rapport.donnees;
  const t = rapport.texte;

  return (
    <article className="mt-4 rounded-xl border border-line bg-panel p-4">
      <div className="flex items-start justify-between gap-2">
        <h3 className="font-display text-[16px] font-semibold">{titreRapport(rapport.genre, rapport.debut, rapport.fin)}</h3>
        <button
          type="button"
          onClick={() => window.print()}
          className="min-h-[44px] shrink-0 rounded-lg border border-line px-3 text-[13px] text-lagoon print:hidden"
        >
          Imprimer
        </button>
      </div>
      <p className="text-[12.5px] text-mist-dim">
        {d?.territoire ?? ""} · fait le {dateCourte(rapport.created_at)} à {heureCourte(rapport.created_at)}
      </p>

      {rapport.statut === "en_cours" && (
        <p className="mt-3 text-[14px] text-mist-dim">L&apos;IA rédige ce rapport…</p>
      )}
      {rapport.statut === "echec" && (
        <p className="mt-3 text-[14px] text-mist-dim">
          L&apos;IA n&apos;a pas pu rédiger ce rapport. Voici les chiffres du territoire.
        </p>
      )}
      {t && <p className="mt-3 text-[15px] leading-relaxed">{t.resume}</p>}

      {d && (
        <>
          <h4 className="mt-4 text-[14px] font-semibold">
            {d.total} signalement{d.total > 1 ? "s" : ""}{" "}
            <span className="font-normal text-mist-dim">({variation(d.total, d.total_avant, rapport.genre)})</span>
          </h4>
          {d.categories.length > 0 && (
            <ul className="mt-1 text-[14px]">
              {d.categories
                .filter((c) => c.n > 0 || c.avant > 0)
                .map((c) => (
                  <li key={c.type} className="flex justify-between border-b border-line/50 py-1">
                    <span>{libelleType(c.type)}</span>
                    <span className="text-mist-dim">
                      {c.n} <span className="text-[12.5px]">(avant : {c.avant})</span>
                    </span>
                  </li>
                ))}
            </ul>
          )}

          <h4 className="mt-4 text-[14px] font-semibold">Dangers en cours</h4>
          {d.en_cours.length === 0 ? (
            <p className="text-[14px] text-mist-dim">Rien de signalé à la fin de la période.</p>
          ) : (
            <ul className="mt-1 space-y-1 text-[14px]">
              {d.en_cours.map((e, i) => (
                <li key={i}>
                  {libelleType(e.type)} · {e.lieu ?? "lieu non précisé"}{" "}
                  <span className="text-[12.5px] text-mist-dim">
                    ({libelleNiveau(e.niveau)}, depuis le {dateCourte(e.depuis)} {heureCourte(e.depuis)})
                  </span>
                </li>
              ))}
            </ul>
          )}

          <h4 className="mt-4 text-[14px] font-semibold">Endroits qui reviennent (90 jours)</h4>
          {d.repetes.length === 0 ? (
            <p className="text-[14px] text-mist-dim">Aucun endroit signalé plusieurs jours.</p>
          ) : (
            <ul className="mt-1 space-y-1 text-[14px]">
              {d.repetes.map((r, i) => (
                <li key={i}>
                  {libelleType(r.type)} · {r.lieu ?? "lieu non précisé"}{" "}
                  <span className="text-[12.5px] text-mist-dim">
                    (signalé {r.fois} jours différents, dernier le {dateCourte(r.derniere)})
                  </span>
                </li>
              ))}
            </ul>
          )}

          {d.chantiers.length > 0 && (
            <>
              <h4 className="mt-4 text-[14px] font-semibold">Chantiers en cours</h4>
              <ul className="mt-1 space-y-1 text-[14px]">
                {d.chantiers.map((c, i) => (
                  <li key={i}>
                    {c.lieu ?? "lieu non précisé"}
                    {c.fin && <span className="text-[12.5px] text-mist-dim"> · fin annoncée le {dateCourte(c.fin)}</span>}
                  </li>
                ))}
              </ul>
            </>
          )}
        </>
      )}

      {t && t.points.length > 0 && (
        <>
          <h4 className="mt-4 text-[14px] font-semibold">À retenir</h4>
          <ul className="mt-1 list-disc space-y-1 pl-5 text-[14px]">
            {t.points.map((p, i) => (
              <li key={i}>{p}</li>
            ))}
          </ul>
        </>
      )}
      {t && t.priorites.length > 0 && (
        <>
          <h4 className="mt-4 text-[14px] font-semibold">À regarder en priorité</h4>
          <ol className="mt-1 list-decimal space-y-1 pl-5 text-[14px]">
            {t.priorites.map((p, i) => (
              <li key={i}>
                <strong>{p.lieu}</strong> : {p.raison}
              </li>
            ))}
          </ol>
        </>
      )}

      {t?.annonce && (
        <div className="mt-4 rounded-lg border border-line bg-panel-2 p-3 print:hidden">
          <p className="text-[12.5px] text-mist-dim">Annonce proposée pour les habitants</p>
          <p className="mt-1 text-[14px]">{t.annonce}</p>
          {peutAnnoncer && territoire && !annonce && (
            <button
              type="button"
              onClick={() => setAnnonce(true)}
              className="mt-2 min-h-[44px] w-full rounded-lg border border-line px-3 text-[14px] text-lagoon"
            >
              Relire et publier cette annonce
            </button>
          )}
        </div>
      )}
      {annonce && territoire && t?.annonce && (
        <FormulaireAnnonce
          orgId={org.id}
          nomOrg={org.nom}
          libelleTerritoire={territoire.genre === "commune" ? "la commune" : "la province"}
          abonnes={null}
          texteInitial={t.annonce}
          onAnnuler={() => setAnnonce(false)}
          onPublie={(notifiee) => {
            setAnnonce(false);
            setMessage(notifiee ? "Annonce publiée et notifiée aux abonnés du territoire." : "Annonce publiée.");
          }}
        />
      )}
      {message && (
        <p className="mt-2 text-[14px] text-lagoon" role="status">
          {message}
        </p>
      )}
      <p className="mt-4 text-[12px] text-mist-dim">
        Chiffres calculés par Vigie NC à partir des signalements de la carte ; texte rédigé par l&apos;IA. Ce rapport dit
        ce qui a été signalé, pas l&apos;état réel de chaque route.
      </p>
    </article>
  );
}
