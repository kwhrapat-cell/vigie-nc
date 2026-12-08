"use client";

import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { libelleCategorie, messageErreurOrg, ROLE_LIBELLES } from "@/lib/org";
import { compteConnecte, monOrganisation, type MonOrganisation } from "@/lib/org-client";
import { OrgCarte, OrgEntete } from "../OrgEntete";

/**
 * Espace d'une organisation. Étape 2a : en-tête (nom, catégorie, mon rôle).
 * Le tableau de bord (carte à 3 sources, signalements privés, membres)
 * arrive aux étapes 2b et 2c. La base ne montre l'organisation qu'à ses
 * membres : pour les autres, elle « n'existe pas ».
 */
export default function EspaceOrganisationPage() {
  const router = useRouter();
  const params = useParams<{ slug: string }>();
  const slug = typeof params?.slug === "string" ? params.slug : "";
  const [org, setOrg] = useState<MonOrganisation | null | undefined>(undefined);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    let actif = true;
    (async () => {
      const compte = await compteConnecte();
      if (!compte) {
        router.replace(`/org/connexion?suite=/org/${encodeURIComponent(slug)}`);
        return;
      }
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
  }, [router, slug]);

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
        {org && (
          <>
            <h1 className="font-display text-[22px] font-bold">{org.nom}</h1>
            <p className="mt-1 text-[13.5px] text-mist-dim">
              {libelleCategorie(org.categorie)} · Vous êtes {ROLE_LIBELLES[org.role].toLowerCase()}
            </p>
            {org.statut === "suspendu" && (
              <p className="mt-3 rounded-lg border border-ochre/40 bg-ochre/10 px-3 py-2 text-[14px] text-ochre">
                Espace suspendu : consultation seulement. Contactez l&apos;équipe Vigie NC.
              </p>
            )}
            <p className="mt-4 text-[14.5px] leading-relaxed text-mist-dim">
              Le tableau de bord arrive très bientôt : la carte avec les signalements citoyens, les points officiels
              « Vérifié » et vos signalements privés, puis la gestion des membres.
            </p>
            <Link href="/org" className="mt-4 inline-flex min-h-[44px] items-center text-[14px] text-lagoon underline">
              Mes organisations
            </Link>
          </>
        )}
      </OrgCarte>
    </main>
  );
}
