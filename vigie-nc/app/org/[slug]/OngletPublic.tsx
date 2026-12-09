"use client";

import { useCallback, useEffect, useState } from "react";
import { finAnnonce } from "@/components/AnnonceBanner";
import { PrimaryButton, TypeTile } from "@/components/ui";
import { formatAge } from "@/lib/geo";
import { messageErreurOrg, peutPublier } from "@/lib/org";
import {
  annoncesOrg,
  publicationsOrg,
  retirerAnnonce,
  terminerPublication,
  type AnnoncesOrg,
  type MonOrganisation,
  type Publication,
} from "@/lib/org-client";
import { libelleTerritoire, type Territoire } from "@/lib/territoire";
import { ANNONCE_NIVEAU_LABELS, REPORT_TYPE_LABELS } from "@/lib/types";
import { FormulaireAnnonce } from "./FormulaireAnnonce";
import { FormulairePublication, type PublicationInitiale } from "./FormulairePublication";

const COULEUR_NIVEAU = {
  info: "border-lagoon/50 text-lagoon",
  vigilance: "border-warn/60 text-warn",
  urgence: "border-danger/60 text-danger",
} as const;

function finLisible(p: Publication): string {
  if (!p.actif) return "Terminé";
  if (p.fin_annoncee) {
    const d = new Date(`${p.fin_annoncee}T12:00:00`);
    return `Jusqu'au ${d.toLocaleDateString("fr-FR", { day: "numeric", month: "short" })}`;
  }
  const h = Math.max(0, Math.round((new Date(p.expires_at).getTime() - Date.now()) / 3_600_000));
  return h <= 1 ? "Encore moins d'1 h" : h < 48 ? `Encore ${h} h` : `Encore ${Math.round(h / 24)} jours`;
}

/**
 * Onglet Public (étape 3a) : ce que l'espace montre aux habitants.
 *   - points sur la carte PUBLIQUE, badge « Vérifié · <nom> » ;
 *   - annonces (bandeau en haut de l'appli), vues seulement dans le
 *     territoire (décisions « 1a, 2a, 3a » du 09/12/2026).
 * Publier, terminer, retirer : propriétaire, admin, opérateur.
 * `demande` : ouvrir le formulaire d'un point (bouton « Publier un point »
 * de l'en-tête, ou « Vérifier » du tableau de bord avec `initial`) ; un
 * nouveau `numero` rouvre le formulaire.
 */
export interface DemandePublication {
  numero: number;
  initial?: PublicationInitiale | null;
}

export function OngletPublic({
  org,
  territoire,
  onCarteChange,
  demande,
}: {
  org: MonOrganisation;
  territoire: Territoire | null | undefined;
  onCarteChange: () => void;
  demande?: DemandePublication | null;
}) {
  const aTerritoire = Boolean(org.commune_code || org.province);
  const publier = peutPublier(org.role, org.statut, aTerritoire);
  const [liste, setListe] = useState<Publication[] | null>(null);
  const [annonces, setAnnonces] = useState<AnnoncesOrg | null>(null);
  const [formulaire, setFormulaire] = useState<"point" | "annonce" | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [occupe, setOccupe] = useState<string | null>(null);
  const [initial, setInitial] = useState<PublicationInitiale | null>(null);

  // Formulaire ouvert depuis l'en-tête ou le tableau de bord.
  const numeroDemande = demande?.numero ?? 0;
  const initialDemande = demande?.initial ?? null;
  useEffect(() => {
    if (!numeroDemande || !publier) return;
    setMessage(null);
    setInitial(initialDemande);
    setFormulaire("point");
    // eslint-disable-next-line react-hooks/exhaustive-deps -- seul un nouveau numéro rouvre
  }, [numeroDemande, publier]);

  const charger = useCallback(async () => {
    try {
      const [points, ann] = await Promise.all([publicationsOrg(org.id), annoncesOrg(org.id)]);
      setListe(points);
      setAnnonces(ann);
    } catch (e) {
      setErreur(messageErreurOrg(e, "Impossible de charger vos publications."));
      setListe((l) => l ?? []);
      setAnnonces((a) => a ?? { annonces: [], publiees_24h: 0, notifiees_24h: 0, abonnes: 0 });
    }
  }, [org.id]);

  async function retirer(id: string) {
    if (!window.confirm("Retirer cette annonce ? Elle disparaît tout de suite des téléphones.")) return;
    setOccupe(id);
    setErreur(null);
    setMessage(null);
    try {
      await retirerAnnonce(org.id, id);
      await charger();
    } catch (e) {
      setErreur(messageErreurOrg(e, "Impossible de retirer cette annonce."));
    } finally {
      setOccupe(null);
    }
  }

  useEffect(() => {
    if (aTerritoire) charger();
  }, [aTerritoire, charger]);

  async function terminer(p: Publication) {
    if (!window.confirm("Retirer ce point de la carte publique ?")) return;
    setOccupe(p.id);
    setErreur(null);
    setMessage(null);
    try {
      await terminerPublication(org.id, p.id);
      await charger();
      onCarteChange();
    } catch (e) {
      setErreur(messageErreurOrg(e, "Impossible de retirer ce point."));
    } finally {
      setOccupe(null);
    }
  }

  if (!aTerritoire) {
    return (
      <section className="mt-3 rounded-xl border border-line bg-panel px-4 py-4 text-[14.5px] leading-relaxed text-mist-dim">
        Publier pour les habitants (points sur la carte publique, annonces) est réservé aux espaces de commune ou de
        province, dans leur territoire. Votre espace garde ses signalements privés.
      </section>
    );
  }

  return (
    <section className="mt-3">
      <p className="text-[14px] leading-relaxed text-mist-dim">
        Un <strong className="text-mist">point</strong> apparaît sur la carte de tous avec le badge{" "}
        <span className="font-semibold text-lagoon">« Vérifié · {org.nom} »</span>. Une{" "}
        <strong className="text-mist">annonce</strong> s&apos;affiche en haut de l&apos;appli, seulement chez les
        habitants de votre territoire.
      </p>

      {message && (
        <p className="mt-3 rounded-lg border border-lagoon/40 bg-lagoon/10 px-3 py-2 text-[14px] text-mist" role="status">
          {message}
        </p>
      )}
      {erreur && (
        <p className="mt-3 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}

      {publier && !formulaire && (
        <div className="mt-3 grid grid-cols-2 gap-2">
          <PrimaryButton
            className="min-h-[48px] px-2"
            disabled={!territoire}
            onClick={() => {
              setMessage(null);
              setInitial(null);
              setFormulaire("point");
            }}
          >
            {territoire === undefined ? "Chargement…" : "Publier un point"}
          </PrimaryButton>
          <PrimaryButton
            className="min-h-[48px] px-2"
            disabled={!territoire}
            onClick={() => {
              setMessage(null);
              setFormulaire("annonce");
            }}
          >
            {territoire === undefined ? "Chargement…" : "Publier une annonce"}
          </PrimaryButton>
        </div>
      )}
      {publier && territoire === null && (
        <p className="mt-2 text-[13.5px] text-mist-dim">Contour du territoire indisponible : vérifiez la connexion.</p>
      )}
      {!publier && (
        <p className="mt-3 text-[13.5px] text-mist-dim">
          {org.statut === "suspendu"
            ? "Espace suspendu : publication impossible."
            : "Votre rôle (lecteur) permet de consulter ces publications, pas d'en faire."}
        </p>
      )}

      {formulaire === "annonce" && territoire && (
        <FormulaireAnnonce
          orgId={org.id}
          nomOrg={org.nom}
          libelleTerritoire={territoire.genre === "commune" ? "la commune" : "la province"}
          abonnes={annonces ? annonces.abonnes : null}
          onAnnuler={() => setFormulaire(null)}
          onPublie={(notifiee) => {
            setFormulaire(null);
            setMessage(
              notifiee
                ? "Annonce publiée ; la notification part aux téléphones abonnés de votre territoire."
                : "Annonce publiée pour les habitants de votre territoire.",
            );
            charger();
          }}
        />
      )}

      {formulaire === "point" && territoire && (
        <FormulairePublication
          key={`${numeroDemande}-${initial ? "v" : "n"}`}
          initial={initial}
          orgId={org.id}
          nomOrg={org.nom}
          territoire={territoire}
          onAnnuler={() => {
            setFormulaire(null);
            setInitial(null);
          }}
          onPublie={(resultat) => {
            setInitial(null);
            setFormulaire(null);
            setMessage(
              resultat === "verifie_existant"
                ? "Un signalement d'habitant au même endroit est maintenant marqué « Vérifié » à votre nom."
                : "Point publié sur la carte publique.",
            );
            charger();
            onCarteChange();
          }}
        />
      )}

      <h2 className="mt-6 font-display text-[16px] font-semibold">
        Annonces{territoire ? ` · ${libelleTerritoire(territoire)}` : ""}
      </h2>
      {annonces === null && <p className="mt-2 text-[14.5px] text-mist-dim">Chargement…</p>}
      {annonces && annonces.annonces.length === 0 && (
        <p className="mt-2 text-[14.5px] text-mist-dim">Aucune annonce ces 7 derniers jours.</p>
      )}
      {annonces && annonces.annonces.length > 0 && (
        <ul className="mt-2 space-y-2">
          {annonces.annonces.map((a) => (
            <li key={a.id} className={`rounded-xl border border-line bg-panel px-3 py-3 ${a.actif ? "" : "opacity-70"}`}>
              <div className="flex items-start justify-between gap-2">
                <span className={`rounded-full border px-2 py-0.5 text-[12px] font-semibold ${COULEUR_NIVEAU[a.niveau]}`}>
                  {ANNONCE_NIVEAU_LABELS[a.niveau]}
                </span>
                <span className="text-right text-[12.5px] text-mist-dim">
                  {a.actif ? finAnnonce(a.expires_at) : a.retiree_at ? "Retirée" : "Terminée"}
                </span>
              </div>
              <p className="mt-1.5 whitespace-pre-line text-[14.5px] leading-relaxed">{a.texte}</p>
              <p className="mt-1 text-[12.5px] text-mist-dim">
                {formatAge(a.created_at)}
                {a.par ? ` · par ${a.par}` : ""}
                {a.notifier ? (a.envoyee ? " · notification envoyée" : " · notification demandée") : ""}
              </p>
              {publier && a.actif && (
                <div className="mt-2 flex justify-end">
                  <button
                    type="button"
                    disabled={occupe === a.id}
                    onClick={() => retirer(a.id)}
                    className="min-h-[44px] rounded-lg border border-line px-3 text-[13.5px] text-mist disabled:opacity-50"
                  >
                    {occupe === a.id ? "…" : "Retirer l'annonce"}
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}

      <h2 className="mt-6 font-display text-[16px] font-semibold">Points sur la carte</h2>
      {liste === null && <p className="mt-2 text-[14.5px] text-mist-dim">Chargement…</p>}
      {liste && liste.length === 0 && (
        <p className="mt-2 text-[14.5px] text-mist-dim">Aucun point publié en ce moment.</p>
      )}
      {liste && liste.length > 0 && (
        <ul className="mt-2 space-y-2">
          {liste.map((p) => (
            <li
              key={p.id}
              className={`rounded-xl border border-line bg-panel px-3 py-3 ${p.actif ? "" : "opacity-70"}`}
            >
              <div className="flex gap-3">
                <TypeTile type={p.type} size={36} />
                <div className="min-w-0 flex-1">
                  <div className="flex items-start justify-between gap-2">
                    <p className="font-display font-semibold leading-tight">{REPORT_TYPE_LABELS[p.type]}</p>
                    <span
                      className={`shrink-0 rounded-full border px-2 py-0.5 text-[12px] font-semibold ${
                        p.actif ? "border-lagoon/50 text-lagoon" : "border-line text-mist-dim"
                      }`}
                    >
                      {finLisible(p)}
                    </span>
                  </div>
                  {p.lieu && <p className="text-[14px]">{p.lieu}</p>}
                  <p className="text-[12.5px] text-mist-dim">
                    {formatAge(p.publie_le)}
                    {p.par ? ` · par ${p.par}` : ""}
                    {p.confirmations > 0 ? ` · ${p.confirmations} confirmation${p.confirmations > 1 ? "s" : ""}` : ""}
                  </p>
                  {p.description && <p className="mt-1 text-[14px] leading-relaxed">{p.description}</p>}
                </div>
              </div>
              {publier && p.actif && (
                <div className="mt-2 flex justify-end">
                  <button
                    type="button"
                    disabled={occupe === p.id}
                    onClick={() => terminer(p)}
                    className="min-h-[44px] rounded-lg border border-line px-3 text-[13.5px] text-mist disabled:opacity-50"
                  >
                    {occupe === p.id ? "…" : "Terminé, retirer de la carte"}
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
