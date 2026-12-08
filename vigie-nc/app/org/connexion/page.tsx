"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { PrimaryButton, SecondaryButton } from "@/components/ui";
import { codeComplet, emailValide, messageErreurOrg, normaliserCode, suiteSure } from "@/lib/org";
import { compteConnecte, envoyerCode, verifierCode } from "@/lib/org-client";
import { CHAMP, OrgCarte, OrgEntete } from "../OrgEntete";

/**
 * Connexion à l'espace organisation : adresse e-mail, puis code à 6
 * chiffres reçu par e-mail. Pas de mot de passe. Session séparée de
 * l'appli publique (lib/org-client.ts).
 */
export default function ConnexionOrgPage() {
  const router = useRouter();
  const [suite, setSuite] = useState("/org");
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [etape, setEtape] = useState<"email" | "code">("email");
  const [occupe, setOccupe] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    const s = suiteSure(new URLSearchParams(window.location.search).get("suite"));
    setSuite(s);
    compteConnecte()
      .then((c) => c && router.replace(s))
      .catch(() => undefined);
  }, [router]);

  async function demander() {
    if (!emailValide(email)) {
      setErreur("Adresse e-mail invalide.");
      return;
    }
    setOccupe(true);
    setErreur(null);
    try {
      await envoyerCode(email);
      setEtape("code");
      setCode("");
    } catch (e) {
      setErreur(messageErreurOrg(e, "Envoi impossible pour le moment. Réessayez dans quelques minutes."));
    } finally {
      setOccupe(false);
    }
  }

  async function verifier() {
    if (!codeComplet(code)) return;
    setOccupe(true);
    setErreur(null);
    try {
      await verifierCode(email, code);
      router.replace(suite);
    } catch (e) {
      setErreur(messageErreurOrg(e, "Code incorrect ou expiré."));
      setOccupe(false);
    }
  }

  return (
    <main className="min-h-[100dvh] pb-10">
      <OrgEntete />
      <OrgCarte>
        <h1 className="font-display text-[22px] font-bold">Vigie NC Organisations</h1>
        <p className="mt-1 text-[14.5px] leading-relaxed text-mist-dim">
          L&apos;espace des communes, entreprises et partenaires. Connectez-vous avec votre adresse e-mail
          professionnelle.
        </p>

        {etape === "email" ? (
          <>
            <label htmlFor="org-email" className="mt-4 block text-[14px] text-mist-dim">
              Adresse e-mail
            </label>
            <input
              id="org-email"
              type="email"
              inputMode="email"
              autoComplete="email"
              autoCapitalize="none"
              spellCheck={false}
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              onKeyDown={(e) => e.key === "Enter" && demander()}
              className={CHAMP}
            />
            {erreur && (
              <p className="mt-2 text-[14px] text-danger" role="alert">
                {erreur}
              </p>
            )}
            <PrimaryButton className="mt-3" disabled={occupe || !email.trim()} onClick={demander}>
              {occupe ? "Envoi…" : "Recevoir un code"}
            </PrimaryButton>
          </>
        ) : (
          <>
            <p className="mt-4 text-[14.5px] leading-relaxed">
              Code envoyé à <strong className="break-all">{email.trim()}</strong>. Il arrive en général en moins
              d&apos;une minute (pensez aux courriers indésirables).
            </p>
            <label htmlFor="org-code" className="mt-4 block text-[14px] text-mist-dim">
              Code reçu
            </label>
            <input
              id="org-code"
              inputMode="numeric"
              autoComplete="one-time-code"
              pattern="[0-9]*"
              value={code}
              onChange={(e) => setCode(normaliserCode(e.target.value))}
              onKeyDown={(e) => e.key === "Enter" && verifier()}
              className={`${CHAMP} font-mono text-[22px] tracking-[0.3em] text-center`}
            />
            {erreur && (
              <p className="mt-2 text-[14px] text-danger" role="alert">
                {erreur}
              </p>
            )}
            <PrimaryButton className="mt-3" disabled={occupe || !codeComplet(code)} onClick={verifier}>
              {occupe ? "Vérification…" : "Se connecter"}
            </PrimaryButton>
            <SecondaryButton
              className="mt-2"
              disabled={occupe}
              onClick={() => {
                setEtape("email");
                setErreur(null);
              }}
            >
              Changer d&apos;adresse ou renvoyer un code
            </SecondaryButton>
          </>
        )}

        <p className="mt-4 text-[13px] leading-relaxed text-mist-dim">
          Votre utilisation de l&apos;appli publique (signalements, votes) reste anonyme et n&apos;est jamais liée à
          ce compte. <Link href="/" className="text-lagoon underline">Retour à la carte</Link>
        </p>
      </OrgCarte>
    </main>
  );
}
