"use client";

import { useCallback, useEffect, useState } from "react";
import { PrimaryButton, TypeTile } from "@/components/ui";
import { formatAge } from "@/lib/geo";
import { messageErreurOrg, peutPublier } from "@/lib/org";
import { publicationsOrg, terminerPublication, type MonOrganisation, type Publication } from "@/lib/org-client";
import type { Territoire } from "@/lib/territoire";
import { REPORT_TYPE_LABELS } from "@/lib/types";
import { FormulairePublication } from "./FormulairePublication";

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
 * Onglet Public (étape 3a) : ce que l'espace a publié sur la carte PUBLIQUE,
 * visible de tous les habitants avec le badge « Vérifié · <nom> ».
 * Publier et terminer : propriétaire, admin, opérateur, dans le territoire.
 */
export function OngletPublic({
  org,
  territoire,
  onCarteChange,
}: {
  org: MonOrganisation;
  territoire: Territoire | null | undefined;
  onCarteChange: () => void;
}) {
  const aTerritoire = Boolean(org.commune_code || org.province);
  const publier = peutPublier(org.role, org.statut, aTerritoire);
  const [liste, setListe] = useState<Publication[] | null>(null);
  const [formulaire, setFormulaire] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const [occupe, setOccupe] = useState<string | null>(null);

  const charger = useCallback(async () => {
    try {
      setListe(await publicationsOrg(org.id));
    } catch (e) {
      setErreur(messageErreurOrg(e, "Impossible de charger vos publications."));
      setListe((l) => l ?? []);
    }
  }, [org.id]);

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
        Publier sur la carte publique est réservé aux espaces de commune ou de province, dans leur territoire. Votre
        espace garde ses signalements privés.
      </section>
    );
  }

  return (
    <section className="mt-3">
      <p className="text-[14px] leading-relaxed text-mist-dim">
        Ce que vous publiez ici apparaît sur la carte de tous les habitants avec le badge{" "}
        <span className="font-semibold text-lagoon">« Vérifié · {org.nom} »</span>. Pour un danger, les habitants
        abonnés aux alertes autour du point sont prévenus.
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
        <PrimaryButton
          className="mt-3 min-h-[48px]"
          disabled={!territoire}
          onClick={() => {
            setMessage(null);
            setFormulaire(true);
          }}
        >
          {territoire === undefined ? "Chargement du territoire…" : "Publier un point"}
        </PrimaryButton>
      )}
      {publier && territoire === null && (
        <p className="mt-2 text-[13.5px] text-mist-dim">Contour du territoire indisponible : vérifiez la connexion.</p>
      )}
      {!publier && (
        <p className="mt-3 text-[13.5px] text-mist-dim">
          {org.statut === "suspendu"
            ? "Espace suspendu : publication impossible."
            : "Votre rôle (lecteur) permet de consulter ces points, pas d'en publier."}
        </p>
      )}

      {formulaire && territoire && (
        <FormulairePublication
          orgId={org.id}
          nomOrg={org.nom}
          territoire={territoire}
          onAnnuler={() => setFormulaire(false)}
          onPublie={(resultat) => {
            setFormulaire(false);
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

      {liste === null && <p className="mt-4 text-[14.5px] text-mist-dim">Chargement…</p>}
      {liste && liste.length === 0 && !formulaire && (
        <p className="mt-4 text-[14.5px] text-mist-dim">Aucun point publié en ce moment.</p>
      )}
      {liste && liste.length > 0 && (
        <ul className="mt-4 space-y-2">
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
