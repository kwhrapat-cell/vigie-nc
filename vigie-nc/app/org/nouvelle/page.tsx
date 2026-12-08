"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { PrimaryButton } from "@/components/ui";
import { CONTACT_MAILTO } from "@/lib/legal";
import { CATEGORIES, erreurNom, erreurSlug, messageErreurOrg, slugDepuisNom, type OrgCategorie } from "@/lib/org";
import { compteConnecte, creerOrganisation, peutCreer, territoiresLibres } from "@/lib/org-client";
import { genreTerritoire, PROVINCES, type TerritoireChoix } from "@/lib/territoire";
import { CHAMP, OrgCarte, OrgEntete } from "../OrgEntete";

/**
 * Créer une organisation. Pendant la phase pilote, réservé aux adresses
 * autorisées par l'équipe (migration 06) : la base refuse les autres.
 * Une commune ou une province choisit son territoire officiel (étape 2d) :
 * un seul espace actif par commune ou province, vérifié par la base.
 */
export default function NouvelleOrganisationPage() {
  const router = useRouter();
  const [autorise, setAutorise] = useState<boolean | null>(null);
  const [nom, setNom] = useState("");
  const [slug, setSlug] = useState("");
  const [slugTouche, setSlugTouche] = useState(false);
  const [categorie, setCategorie] = useState<OrgCategorie>("commune");
  const [occupe, setOccupe] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [territoires, setTerritoires] = useState<{ communes: TerritoireChoix[]; provinces: TerritoireChoix[] } | null>(
    null,
  );
  const [erreurTerritoires, setErreurTerritoires] = useState(false);
  const [territoire, setTerritoire] = useState("");

  useEffect(() => {
    (async () => {
      const compte = await compteConnecte();
      if (!compte) {
        router.replace("/org/connexion?suite=/org/nouvelle");
        return;
      }
      const ok = await peutCreer();
      setAutorise(ok);
      if (ok) {
        territoiresLibres()
          .then(setTerritoires)
          .catch(() => setErreurTerritoires(true));
      }
    })();
  }, [router]);

  const genre = genreTerritoire(categorie);
  const choix = genre === "commune" ? territoires?.communes : genre === "province" ? territoires?.provinces : undefined;

  const slugFinal = slugTouche ? slug : slugDepuisNom(nom);
  const errNom = nom ? erreurNom(nom) : null;
  const errSlug = slugFinal ? erreurSlug(slugFinal) : null;
  const territoireOk = !genre || (choix ?? []).some((t) => t.code === territoire && !t.pris);
  const pret = !occupe && !erreurNom(nom) && !erreurSlug(slugFinal) && territoireOk;

  async function creer() {
    if (!pret) return;
    setOccupe(true);
    setErreur(null);
    try {
      await creerOrganisation(slugFinal, nom, categorie, genre ? territoire : null);
      router.replace(`/org/${slugFinal}`);
    } catch (e) {
      setErreur(messageErreurOrg(e, "Création impossible pour le moment. Réessayez."));
      setOccupe(false);
    }
  }

  return (
    <main className="min-h-[100dvh] pb-10">
      <OrgEntete />
      <OrgCarte>
        <h1 className="font-display text-[22px] font-bold">Créer une organisation</h1>

        {autorise === null && <p className="mt-4 text-[14.5px] text-mist-dim">Chargement…</p>}

        {autorise === false && (
          <p className="mt-3 text-[14.5px] leading-relaxed text-mist-dim">
            Pendant la phase pilote, les espaces sont créés par l&apos;équipe Vigie NC.{" "}
            <a href={CONTACT_MAILTO} className="text-lagoon underline">
              Écrivez-nous
            </a>{" "}
            pour en demander un. <Link href="/org" className="text-lagoon underline">Retour</Link>
          </p>
        )}

        {autorise && (
          <>
            <label htmlFor="org-nom" className="mt-4 block text-[14px] text-mist-dim">
              Nom affiché
            </label>
            <input
              id="org-nom"
              value={nom}
              maxLength={100}
              placeholder="Ville de Païta"
              onChange={(e) => setNom(e.target.value)}
              className={CHAMP}
            />
            {errNom && <p className="mt-1 text-[13.5px] text-danger">{errNom}</p>}

            <label htmlFor="org-slug" className="mt-4 block text-[14px] text-mist-dim">
              Adresse de l&apos;espace
            </label>
            <div className="mt-2 flex items-center rounded-xl border border-line bg-panel-2 focus-within:border-lagoon">
              <span className="pl-3 text-[14px] text-mist-dim">vigie-nc.com/org/</span>
              <input
                id="org-slug"
                value={slugFinal}
                maxLength={40}
                autoCapitalize="none"
                spellCheck={false}
                onChange={(e) => {
                  setSlugTouche(true);
                  setSlug(e.target.value.toLowerCase());
                }}
                className="min-w-0 flex-1 bg-transparent px-1 py-3 text-[15px] focus:outline-none"
              />
            </div>
            {errSlug && <p className="mt-1 text-[13.5px] text-danger">{errSlug}</p>}

            <label htmlFor="org-categorie" className="mt-4 block text-[14px] text-mist-dim">
              Catégorie
            </label>
            <select
              id="org-categorie"
              value={categorie}
              onChange={(e) => {
                setCategorie(e.target.value as OrgCategorie);
                setTerritoire("");
              }}
              className={`${CHAMP} min-h-[48px]`}
            >
              {CATEGORIES.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.label}
                </option>
              ))}
            </select>

            {genre && (
              <>
                <label htmlFor="org-territoire" className="mt-4 block text-[14px] text-mist-dim">
                  {genre === "commune" ? "Commune" : "Province"}
                </label>
                <select
                  id="org-territoire"
                  value={territoire}
                  disabled={!choix}
                  onChange={(e) => setTerritoire(e.target.value)}
                  className={`${CHAMP} min-h-[48px]`}
                >
                  <option value="">{choix ? "Choisir…" : "Chargement…"}</option>
                  {(choix ?? []).map((t) => (
                    <option key={t.code} value={t.code} disabled={t.pris}>
                      {t.nom}
                      {genre === "commune" ? ` (${PROVINCES[t.province]})` : ""}
                      {t.pris ? " — a déjà son espace" : ""}
                    </option>
                  ))}
                </select>
                {erreurTerritoires && (
                  <p className="mt-1 text-[13.5px] text-danger">
                    Liste indisponible. Vérifiez la connexion et rechargez la page.
                  </p>
                )}
                <p className="mt-1 text-[13px] leading-relaxed text-mist-dim">
                  L&apos;espace reçoit les limites officielles {genre === "commune" ? "de la commune" : "de ses communes"}{" "}
                  : la carte s&apos;y cadre. Une seule organisation par {genre === "commune" ? "commune" : "province"} ;
                  ce choix ne se change plus ensuite.
                </p>
              </>
            )}

            {erreur && (
              <p className="mt-3 text-[14px] text-danger" role="alert">
                {erreur}
              </p>
            )}
            <PrimaryButton className="mt-4" disabled={!pret} onClick={creer}>
              {occupe ? "Création…" : "Créer l'espace"}
            </PrimaryButton>
            <p className="mt-3 text-[13px] leading-relaxed text-mist-dim">
              Vous en serez le propriétaire. L&apos;espace démarre en version d&apos;essai ; rien n&apos;apparaît
              sur la carte publique.
            </p>
          </>
        )}
      </OrgCarte>
    </main>
  );
}
