"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { PrimaryButton, SecondaryButton } from "@/components/ui";
import { libelleTerritoire, type Territoire } from "@/lib/territoire";
import { CATEGORIES, erreurNom, messageErreurOrg, peutGererMembres, type OrgCategorie } from "@/lib/org";
import { modifierOrganisation, quitter, type MonOrganisation } from "@/lib/org-client";
import { CHAMP } from "../OrgEntete";

/**
 * Onglet Réglages : nom et catégorie (propriétaires et admins ; l'adresse
 * /org/<slug> ne change pas), et quitter l'organisation (refusé par la
 * base si c'est le dernier propriétaire).
 */
export function OngletReglages({
  org,
  territoire,
  onModifie,
}: {
  org: MonOrganisation;
  territoire?: Territoire | null;
  onModifie: () => void;
}) {
  // Rattachée à une commune ou une province (étape 2d) : catégorie fixée.
  const rattachee = Boolean(org.commune_code || org.province);
  const router = useRouter();
  const modifiable = peutGererMembres(org.role, org.statut);
  const [nom, setNom] = useState(org.nom);
  const [categorie, setCategorie] = useState<OrgCategorie>(org.categorie);
  const [occupe, setOccupe] = useState(false);
  const [message, setMessage] = useState<{ ok: boolean; texte: string } | null>(null);

  const change = nom.trim() !== org.nom || categorie !== org.categorie;
  const errNom = erreurNom(nom);

  async function enregistrer() {
    if (!change || errNom) return;
    setOccupe(true);
    setMessage(null);
    try {
      await modifierOrganisation(org.id, nom, categorie);
      setMessage({ ok: true, texte: "Enregistré." });
      onModifie();
    } catch (e) {
      setMessage({ ok: false, texte: messageErreurOrg(e, "Enregistrement impossible. Réessayez.") });
    } finally {
      setOccupe(false);
    }
  }

  async function partir() {
    if (!window.confirm(`Quitter « ${org.nom} » ? Vous n'y aurez plus accès, sauf nouvelle invitation.`)) return;
    setOccupe(true);
    setMessage(null);
    try {
      await quitter(org.id);
      router.replace("/org");
    } catch (e) {
      setMessage({ ok: false, texte: messageErreurOrg(e, "Impossible de quitter l'organisation.") });
      setOccupe(false);
    }
  }

  return (
    <section className="mt-3">
      <div className="rounded-xl border border-line bg-panel-2 px-3 py-4">
        <h2 className="font-display text-[17px] font-semibold">L&apos;espace</h2>
        <label htmlFor="reg-nom" className="mt-3 block text-[14px] text-mist-dim">
          Nom affiché
        </label>
        <input
          id="reg-nom"
          value={nom}
          maxLength={100}
          disabled={!modifiable}
          onChange={(e) => setNom(e.target.value)}
          className={`${CHAMP} disabled:opacity-60`}
        />
        {modifiable && errNom && <p className="mt-1 text-[13.5px] text-danger">{errNom}</p>}

        <label htmlFor="reg-categorie" className="mt-4 block text-[14px] text-mist-dim">
          Catégorie
        </label>
        <select
          id="reg-categorie"
          value={categorie}
          disabled={!modifiable || rattachee}
          onChange={(e) => setCategorie(e.target.value as OrgCategorie)}
          className={`${CHAMP} min-h-[48px] disabled:opacity-60`}
        >
          {CATEGORIES.map((c) => (
            <option key={c.id} value={c.id}>
              {c.label}
            </option>
          ))}
        </select>

        {rattachee && (
          <p className="mt-2 text-[13.5px] leading-relaxed text-mist-dim">
            Territoire : {territoire ? libelleTerritoire(territoire) : "limites officielles"}, fixé à la création. Pour le
            changer, écrivez à l&apos;équipe Vigie NC.
          </p>
        )}

        <p className="mt-4 text-[13.5px] text-mist-dim">
          Adresse : <span className="font-mono">vigie-nc.com/org/{org.slug}</span> (ne change pas)
        </p>

        {modifiable ? (
          <PrimaryButton className="mt-3" disabled={occupe || !change || errNom !== null} onClick={enregistrer}>
            {occupe ? "Enregistrement…" : "Enregistrer"}
          </PrimaryButton>
        ) : (
          <p className="mt-3 text-[13px] text-mist-dim">Seuls les propriétaires et administrateurs modifient l&apos;espace.</p>
        )}
      </div>

      {message && (
        <p className={`mt-3 text-[14px] ${message.ok ? "text-lagoon" : "text-danger"}`} role={message.ok ? "status" : "alert"}>
          {message.texte}
        </p>
      )}

      <div className="mt-4 rounded-xl border border-line bg-panel px-3 py-4">
        <h2 className="font-display text-[16px] font-semibold">Quitter l&apos;organisation</h2>
        <p className="mt-1 text-[13.5px] leading-relaxed text-mist-dim">
          Vous ne verrez plus cet espace. S&apos;il ne reste aucun autre propriétaire, nommez-en un d&apos;abord dans
          l&apos;onglet Membres.
        </p>
        <SecondaryButton className="mt-3 !text-danger" disabled={occupe} onClick={partir}>
          Quitter « {org.nom} »
        </SecondaryButton>
      </div>
    </section>
  );
}
