"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { CONTACT_MAILTO } from "@/lib/legal";
import { libelleCategorie, messageErreurOrg, ROLE_LIBELLES } from "@/lib/org";
import { compteConnecte, deconnecter, mesOrganisations, peutCreer, type MonOrganisation } from "@/lib/org-client";
import { OrgCarte, OrgEntete } from "./OrgEntete";

/** Mes organisations : la liste des espaces dont je suis membre. */
export default function MesOrganisationsPage() {
  const router = useRouter();
  const [email, setEmail] = useState<string | null>(null);
  const [liste, setListe] = useState<MonOrganisation[] | null>(null);
  const [createur, setCreateur] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    let actif = true;
    (async () => {
      const compte = await compteConnecte();
      if (!compte) {
        router.replace("/org/connexion");
        return;
      }
      if (!actif) return;
      setEmail(compte.email);
      try {
        const [orgs, peut] = await Promise.all([mesOrganisations(compte.id), peutCreer()]);
        if (!actif) return;
        setListe(orgs);
        setCreateur(peut);
      } catch (e) {
        if (actif) setErreur(messageErreurOrg(e, "Impossible de charger vos organisations. Vérifiez la connexion."));
      }
    })();
    return () => {
      actif = false;
    };
  }, [router]);

  async function sortir() {
    await deconnecter();
    router.replace("/org/connexion");
  }

  const deconnexion = email && (
    <button type="button" onClick={sortir} className="min-h-[44px] px-3 text-[13px] text-mist-dim underline">
      Se déconnecter
    </button>
  );

  return (
    <main className="min-h-[100dvh] pb-10">
      <OrgEntete droite={deconnexion} />
      <OrgCarte>
        <h1 className="font-display text-[22px] font-bold">Mes organisations</h1>
        {email && <p className="mt-1 text-[13.5px] text-mist-dim break-all">Connecté : {email}</p>}

        {erreur && (
          <p className="mt-4 text-[14px] text-danger" role="alert">
            {erreur}
          </p>
        )}
        {!erreur && liste === null && <p className="mt-4 text-[14.5px] text-mist-dim">Chargement…</p>}

        {liste && liste.length > 0 && (
          <ul className="mt-4 space-y-2">
            {liste.map((o) => (
              <li key={o.id}>
                <Link
                  href={`/org/${o.slug}`}
                  className="flex min-h-[56px] items-center gap-3 rounded-xl border border-line bg-panel-2 px-3 py-3 active:border-lagoon"
                >
                  <div className="min-w-0 flex-1">
                    <p className="font-display font-semibold text-[15.5px] truncate">{o.nom}</p>
                    <p className="text-[13px] text-mist-dim">
                      {libelleCategorie(o.categorie)} · {ROLE_LIBELLES[o.role]}
                      {o.statut === "suspendu" && <span className="text-ochre"> · suspendue</span>}
                    </p>
                  </div>
                  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} aria-hidden className="w-5 h-5 text-mist-dim">
                    <path d="M9 5l7 7-7 7" strokeLinecap="round" strokeLinejoin="round" />
                  </svg>
                </Link>
              </li>
            ))}
          </ul>
        )}

        {liste && liste.length === 0 && (
          <p className="mt-4 text-[14.5px] leading-relaxed text-mist-dim">
            Vous n&apos;êtes membre d&apos;aucune organisation pour l&apos;instant. Si quelqu&apos;un vous a invité,
            ouvrez le lien d&apos;invitation qu&apos;il vous a envoyé.
          </p>
        )}

        {liste &&
          (createur ? (
            <Link
              href="/org/nouvelle"
              className="mt-4 flex min-h-[48px] w-full items-center justify-center rounded-xl bg-primary py-3.5 font-display font-semibold text-[15.5px] text-white active:bg-primary-strong"
            >
              Créer une organisation
            </Link>
          ) : (
            <p className="mt-4 text-[13.5px] leading-relaxed text-mist-dim">
              Vous souhaitez un espace pour votre commune ou votre entreprise ?{" "}
              <a href={CONTACT_MAILTO} className="text-lagoon underline">
                Écrivez à l&apos;équipe Vigie NC
              </a>
              .
            </p>
          ))}
      </OrgCarte>
    </main>
  );
}
