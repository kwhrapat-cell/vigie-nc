"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { PrimaryButton } from "@/components/ui";
import { jetonValide, messageErreurOrg } from "@/lib/org";
import { accepterInvitation, compteConnecte, deconnecter, mesOrganisations, type CompteOrg } from "@/lib/org-client";
import { OrgCarte, OrgEntete } from "../OrgEntete";

/**
 * Lien d'invitation : /org/invitation?jeton=… Il faut être connecté avec
 * l'adresse e-mail invitée ; la base vérifie tout (adresse, une seule
 * fois, ni expirée ni retirée) et répond de la même façon dans tous les
 * cas de refus.
 */
export default function InvitationPage() {
  const router = useRouter();
  const [jeton, setJeton] = useState<string | null | undefined>(undefined);
  const [compte, setCompte] = useState<CompteOrg | null | undefined>(undefined);
  const [occupe, setOccupe] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    const j = new URLSearchParams(window.location.search).get("jeton");
    setJeton(jetonValide(j) ? j : null);
    compteConnecte()
      .then(setCompte)
      .catch(() => setCompte(null));
  }, []);

  useEffect(() => {
    if (jeton && compte === null) {
      router.replace(`/org/connexion?suite=${encodeURIComponent(`/org/invitation?jeton=${jeton}`)}`);
    }
  }, [jeton, compte, router]);

  async function accepter() {
    if (!jeton || !compte) return;
    setOccupe(true);
    setErreur(null);
    try {
      const orgId = await accepterInvitation(jeton);
      const org = (await mesOrganisations(compte.id)).find((o) => o.id === orgId);
      router.replace(org ? `/org/${org.slug}` : "/org");
    } catch (e) {
      setErreur(messageErreurOrg(e, "Impossible d'accepter l'invitation pour le moment."));
      setOccupe(false);
    }
  }

  async function changerDeCompte() {
    await deconnecter();
    setCompte(null);
  }

  return (
    <main className="min-h-[100dvh] pb-10">
      <OrgEntete />
      <OrgCarte>
        <h1 className="font-display text-[22px] font-bold">Invitation</h1>
        {jeton === null && (
          <p className="mt-2 text-[14.5px] leading-relaxed text-mist-dim">
            Ce lien est incomplet. Ouvrez le lien exact reçu, sans le modifier, ou demandez-en un nouveau à la personne qui
            vous a invité.
          </p>
        )}
        {jeton && compte === undefined && <p className="mt-2 text-[14.5px] text-mist-dim">Chargement…</p>}
        {jeton && compte && (
          <>
            <p className="mt-2 text-[14.5px] leading-relaxed">
              Vous êtes connecté avec <strong className="break-all">{compte.email}</strong>. L&apos;invitation doit être
              prévue pour cette adresse.
            </p>
            {erreur && (
              <p className="mt-3 text-[14px] text-danger" role="alert">
                {erreur}
              </p>
            )}
            <PrimaryButton className="mt-4" disabled={occupe} onClick={accepter}>
              {occupe ? "Un instant…" : "Rejoindre l'organisation"}
            </PrimaryButton>
            <button
              type="button"
              onClick={changerDeCompte}
              className="mt-3 min-h-[44px] text-[13.5px] text-lagoon underline"
            >
              Ce n&apos;est pas la bonne adresse ? Changer de compte
            </button>
          </>
        )}
        <p className="mt-4 text-[13px] text-mist-dim">
          <Link href="/org" className="text-lagoon underline">
            Mes organisations
          </Link>
        </p>
      </OrgCarte>
    </main>
  );
}
