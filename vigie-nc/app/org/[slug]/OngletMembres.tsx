"use client";

import { useCallback, useEffect, useState } from "react";
import { PrimaryButton, SecondaryButton } from "@/components/ui";
import {
  emailValide,
  lienInvitation,
  messageErreurOrg,
  messageInvitation,
  peutGererMembres,
  peutRetirerMembre,
  ROLE_AIDES,
  ROLE_LIBELLES,
  rolesAttribuables,
  rolesInvitables,
  type OrgRole,
} from "@/lib/org";
import {
  changerRole,
  invitationsEnAttente,
  inviter,
  membres as lireMembres,
  retirerInvitation,
  retirerMembre,
  type InvitationEnAttente,
  type Membre,
  type MonOrganisation,
} from "@/lib/org-client";
import { CHAMP } from "../OrgEntete";

function dateCourte(iso: string): string {
  return new Date(iso).toLocaleDateString("fr-FR", { day: "numeric", month: "short", timeZone: "Pacific/Noumea" });
}

/**
 * Onglet Membres : la liste (adresse, rôle), changer un rôle, retirer ;
 * inviter par un LIEN à partager soi-même (WhatsApp, SMS, e-mail) ;
 * invitations en attente. Boutons selon le rôle ; la base décide.
 */
export function OngletMembres({
  org,
  lectureSeule = false,
  onMonRoleChange,
}: {
  org: MonOrganisation;
  /** Abonnement terminé : plus d'invitation (changer un rôle, retirer restent possibles). */
  lectureSeule?: boolean;
  onMonRoleChange: () => void;
}) {
  const gerer = peutGererMembres(org.role, org.statut);
  const [liste, setListe] = useState<Membre[] | null>(null);
  const [invitations, setInvitations] = useState<InvitationEnAttente[]>([]);
  const [erreur, setErreur] = useState<string | null>(null);
  const [occupe, setOccupe] = useState<string | null>(null);
  // Invitation
  const [email, setEmail] = useState("");
  const [role, setRole] = useState<OrgRole>("viewer");
  const [lien, setLien] = useState<{ email: string; url: string } | null>(null);
  const [copie, setCopie] = useState(false);

  const charger = useCallback(async () => {
    try {
      setListe(await lireMembres(org.id));
      if (gerer) setInvitations(await invitationsEnAttente(org.id));
    } catch (e) {
      setErreur(messageErreurOrg(e, "Impossible de charger les membres."));
      setListe((l) => l ?? []);
    }
  }, [org.id, gerer]);

  useEffect(() => {
    charger();
  }, [charger]);

  async function agir(cle: string, action: () => Promise<void>, repli: string) {
    setOccupe(cle);
    setErreur(null);
    try {
      await action();
      await charger();
    } catch (e) {
      setErreur(messageErreurOrg(e, repli));
    } finally {
      setOccupe(null);
    }
  }

  async function envoyerInvitation() {
    if (!emailValide(email)) {
      setErreur("Adresse e-mail invalide.");
      return;
    }
    const adresse = email.trim().toLowerCase();
    await agir(
      "inviter",
      async () => {
        const jeton = await inviter(org.id, adresse, role);
        setLien({ email: adresse, url: lienInvitation(window.location.origin, jeton) });
        setCopie(false);
        setEmail("");
      },
      "Invitation impossible. Réessayez.",
    );
  }

  async function copier(texte: string) {
    try {
      await navigator.clipboard.writeText(texte);
      setCopie(true);
    } catch {
      setCopie(false);
    }
  }

  async function partager(texte: string) {
    if (navigator.share) {
      try {
        await navigator.share({ title: `Invitation · ${org.nom}`, text: texte });
        return;
      } catch {
        // partage annulé : rien à faire
      }
    } else {
      await copier(texte);
    }
  }

  return (
    <section className="mt-3">
      {erreur && (
        <p className="mb-3 text-[14px] text-danger" role="alert">
          {erreur}
        </p>
      )}

      {gerer && lectureSeule && (
        <p className="rounded-xl border border-line bg-panel-2 px-3 py-3 text-[14px] text-mist-dim">
          Abonnement terminé : plus de nouvelle invitation. Vous pouvez encore changer un rôle ou retirer un membre.
        </p>
      )}
      {gerer && !lectureSeule && (
        <div className="rounded-xl border border-line bg-panel-2 px-3 py-4">
          <h2 className="font-display text-[17px] font-semibold">Inviter quelqu&apos;un</h2>
          {!lien ? (
            <>
              <label htmlFor="inv-email" className="mt-3 block text-[14px] text-mist-dim">
                Son adresse e-mail
              </label>
              <input
                id="inv-email"
                type="email"
                inputMode="email"
                autoCapitalize="none"
                spellCheck={false}
                value={email}
                onChange={(e) => setEmail(e.target.value)}
                className={CHAMP}
              />
              <p className="mt-3 text-[14px] text-mist-dim">Son rôle</p>
              <div className="mt-2 space-y-2">
                {rolesInvitables(org.role).map((r) => (
                  <label
                    key={r}
                    className={`flex min-h-[48px] cursor-pointer items-center gap-3 rounded-xl border px-3 py-2 ${
                      role === r ? "border-lagoon bg-lagoon/10" : "border-line bg-panel"
                    }`}
                  >
                    <input type="radio" name="inv-role" checked={role === r} onChange={() => setRole(r)} className="h-5 w-5 accent-lagoon" />
                    <span>
                      <span className="block text-[14.5px] font-semibold">{ROLE_LIBELLES[r]}</span>
                      <span className="block text-[12.5px] text-mist-dim">{ROLE_AIDES[r]}</span>
                    </span>
                  </label>
                ))}
              </div>
              <PrimaryButton className="mt-3" disabled={occupe === "inviter" || !email.trim()} onClick={envoyerInvitation}>
                {occupe === "inviter" ? "Création du lien…" : "Créer le lien d'invitation"}
              </PrimaryButton>
            </>
          ) : (
            <>
              <p className="mt-2 text-[14.5px] leading-relaxed">
                Lien prêt pour <strong className="break-all">{lien.email}</strong>. Envoyez-le-lui vous-même (WhatsApp,
                SMS, e-mail) : il devra se connecter avec <strong>cette adresse</strong>.
              </p>
              <p className="mt-2 break-all rounded-lg border border-line bg-panel px-3 py-2 font-mono text-[12.5px]">{lien.url}</p>
              <p className="mt-2 text-[12.5px] text-mist-dim">
                Valable 7 jours, une seule fois. Ce lien ne sera plus affiché : envoyez-le maintenant.
              </p>
              <PrimaryButton className="mt-3" onClick={() => partager(messageInvitation(org.nom, lien.email, lien.url))}>
                Envoyer le lien…
              </PrimaryButton>
              <SecondaryButton className="mt-2" onClick={() => copier(lien.url)}>
                {copie ? "Lien copié" : "Copier le lien"}
              </SecondaryButton>
              <SecondaryButton className="mt-2" onClick={() => setLien(null)}>
                Terminé
              </SecondaryButton>
            </>
          )}
        </div>
      )}

      {gerer && invitations.length > 0 && (
        <div className="mt-4">
          <h2 className="font-display text-[16px] font-semibold">Invitations en attente</h2>
          <ul className="mt-2 space-y-2">
            {invitations.map((i) => (
              <li key={i.id} className="flex items-center gap-3 rounded-xl border border-line bg-panel px-3 py-2">
                <div className="min-w-0 flex-1">
                  <p className="truncate text-[14.5px]">{i.email}</p>
                  <p className="text-[12.5px] text-mist-dim">
                    {ROLE_LIBELLES[i.role]} · expire le {dateCourte(i.expires_at)}
                  </p>
                </div>
                <button
                  type="button"
                  disabled={occupe === i.id}
                  onClick={() => agir(i.id, () => retirerInvitation(i.id), "Impossible de retirer l'invitation.")}
                  className="min-h-[44px] px-2 text-[13.5px] text-danger underline disabled:opacity-50"
                >
                  Retirer
                </button>
              </li>
            ))}
          </ul>
        </div>
      )}

      <h2 className="mt-5 font-display text-[16px] font-semibold">
        Membres{liste ? ` (${liste.length})` : ""}
      </h2>
      {liste === null && <p className="mt-2 text-[14.5px] text-mist-dim">Chargement…</p>}
      {liste && (
        <ul className="mt-2 space-y-2">
          {liste.map((m) => {
            const roles = gerer ? rolesAttribuables(org.role, m.role) : [];
            const retirable = gerer && peutRetirerMembre(org.role, m.role, m.est_moi);
            return (
              <li key={m.user_id} className="rounded-xl border border-line bg-panel px-3 py-3">
                <p className="break-all text-[14.5px] font-semibold">
                  {m.email}
                  {m.est_moi && <span className="font-normal text-mist-dim"> (vous)</span>}
                </p>
                <p className="text-[12.5px] text-mist-dim">Membre depuis le {dateCourte(m.membre_depuis)}</p>
                {roles.length > 0 ? (
                  <div className="mt-2 flex flex-wrap items-center gap-2">
                    <label className="sr-only" htmlFor={`role-${m.user_id}`}>
                      Rôle de {m.email}
                    </label>
                    <select
                      id={`role-${m.user_id}`}
                      value={m.role}
                      disabled={occupe === m.user_id}
                      onChange={(e) => {
                        const nouveau = e.target.value as OrgRole;
                        if (m.est_moi && nouveau !== "owner" && m.role === "owner" &&
                            !window.confirm("Vous allez perdre vos droits de propriétaire. Continuer ?")) return;
                        agir(
                          m.user_id,
                          async () => {
                            await changerRole(org.id, m.user_id, nouveau);
                            if (m.est_moi) onMonRoleChange();
                          },
                          "Changement de rôle impossible.",
                        );
                      }}
                      className="min-h-[44px] rounded-lg border border-line bg-panel-2 px-2 text-[14px]"
                    >
                      {/* Le rôle actuel reste dans la liste même s'il n'est pas attribuable. */}
                      {(roles.includes(m.role) ? roles : [m.role, ...roles]).map((r) => (
                        <option key={r} value={r}>
                          {ROLE_LIBELLES[r]}
                        </option>
                      ))}
                    </select>
                    {retirable && (
                      <button
                        type="button"
                        disabled={occupe === m.user_id}
                        onClick={() => {
                          if (window.confirm(`Retirer ${m.email} de l'organisation ?`)) {
                            agir(m.user_id, () => retirerMembre(org.id, m.user_id), "Impossible de retirer ce membre.");
                          }
                        }}
                        className="ml-auto min-h-[44px] px-2 text-[13.5px] text-danger underline disabled:opacity-50"
                      >
                        Retirer
                      </button>
                    )}
                  </div>
                ) : (
                  <p className="mt-1 text-[13.5px]">{ROLE_LIBELLES[m.role]}</p>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {!gerer && (
        <p className="mt-3 text-[13px] text-mist-dim">
          Seuls les propriétaires et administrateurs invitent des membres et changent les rôles.
        </p>
      )}
    </section>
  );
}
