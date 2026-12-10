"use client";

import { useMemo, useState } from "react";
import { CarteOrganisation, type PointCarte } from "@/components/CarteOrganisation";
import { TypeTile } from "@/components/ui";
import { COULEUR_LIGNE, MESSAGES_VOYAGEURS, type LigneDemo } from "@/lib/demo-pro";
import { formatAgeShort } from "@/lib/geo";
import {
  longueurKm,
  messagePropose,
  MESSAGE_VOYAGEURS_MAX,
  niveauLigne,
  pointsSurLigne,
  texteEtatLigne,
  type TypeMessage,
} from "@/lib/lignes";
import type { SourceCarte } from "@/lib/org";
import type { SignalementPrive } from "@/lib/org-client";
import { envoyerMessageVoyageurs, messagesVoyageurs, type MessageVoyageurs } from "@/lib/org-demo";
import { heureNoumea, statutPoint } from "@/lib/org-tableau";
import { REPORT_TYPE_LABELS, type Report, type ReportType } from "@/lib/types";

interface ElementLigne {
  id: string;
  type: Exclude<ReportType, "sos">;
  lat: number;
  lng: number;
  lieu: string | null;
  depuis: string;
  statut: string;
  chauffeur: boolean;
  officiel: boolean;
}

/**
 * Lignes d'un transporteur et messages aux voyageurs (démonstration SMTI ·
 * réseau Raï, décision de Patrice du 10/12/2026) : PRÉVU POUR LE PILOTE,
 * rien de tel n'existe encore dans la vraie base (affiché comme tel). Pour
 * chaque ligne : ce que signalent les habitants et les chauffeurs le long
 * du tracé, dans l'ordre de la route ; jamais « route libre ».
 */
export function OngletLignes({
  lignes,
  points,
  prives,
}: {
  lignes: LigneDemo[];
  points: Report[];
  prives: SignalementPrive[] | null;
}) {
  const [choisie, setChoisie] = useState(lignes[0]?.id ?? "");
  const [selection, setSelection] = useState<PointCarte | null>(null);
  const [typeMessage, setTypeMessage] = useState<TypeMessage>("retard");
  const [texte, setTexte] = useState<string | null>(null);
  const [envoyes, setEnvoyes] = useState<MessageVoyageurs[]>(() => messagesVoyageurs());
  const [envoye, setEnvoye] = useState<MessageVoyageurs | null>(null);

  const elements = useMemo<ElementLigne[]>(() => {
    const e: ElementLigne[] = points
      .filter((r): r is Report & { type: Exclude<ReportType, "sos"> } => r.type !== "sos")
      .map((r) => ({
        id: `pub-${r.id}`,
        type: r.type,
        lat: r.lat,
        lng: r.lng,
        lieu: r.place ?? null,
        depuis: r.createdAt,
        statut: statutPoint(r).libelle,
        chauffeur: false,
        officiel: Boolean(r.officialSource),
      }));
    for (const s of prives ?? []) {
      if (s.statut === "resolu") continue;
      e.push({
        id: `prv-${s.id}`,
        type: s.type,
        lat: s.lat,
        lng: s.lng,
        lieu: s.lieu,
        depuis: s.created_at,
        statut: s.statut === "en_cours" ? "Chauffeur · pris en charge" : "Chauffeur · à traiter",
        chauffeur: true,
        officiel: false,
      });
    }
    return e;
  }, [points, prives]);

  const etats = useMemo(
    () => lignes.map((l) => ({ ligne: l, sur: pointsSurLigne(elements, l.points), km: longueurKm(l.points) })),
    [lignes, elements],
  );
  const actuel = etats.find((e) => e.ligne.id === choisie) ?? etats[0];
  const premierDanger = actuel?.sur.find((s) => s.danger)?.point ?? null;
  const propose = actuel
    ? messagePropose(typeMessage, actuel.ligne.nom, premierDanger ? { type: premierDanger.type, lieu: premierDanger.lieu } : null)
    : "";
  const message = (texte ?? propose).slice(0, MESSAGE_VOYAGEURS_MAX);

  const pointsCarte = useMemo<PointCarte[]>(
    () =>
      (actuel?.sur ?? []).map(({ point }) => ({
        id: point.id,
        source: (point.chauffeur ? "prive" : point.officiel ? "officiel" : "citoyen") as SourceCarte,
        type: point.type,
        lat: point.lat,
        lng: point.lng,
      })),
    [actuel],
  );
  const traces = useMemo(
    () => lignes.map((l) => ({ id: l.id, points: l.points, couleur: COULEUR_LIGNE, attenue: l.id !== actuel?.ligne.id })),
    [lignes, actuel],
  );

  if (!actuel) return null;

  function envoyer() {
    if (!actuel || message.trim().length < 10) return;
    const m = envoyerMessageVoyageurs({ ligne: actuel.ligne, type: typeMessage, texte: message });
    setEnvoye(m);
    setEnvoyes(messagesVoyageurs().slice());
    setTexte(null);
  }

  return (
    <section className="mt-3 space-y-4 lg:mt-0">
      <p className="rounded-xl border border-lagoon/30 bg-lagoon/5 px-4 py-2.5 text-[13.5px] leading-relaxed text-mist-dim">
        <b className="font-semibold text-lagoon">Prévu pour le pilote</b> · Vos lignes, ce que signalent les habitants et vos
        chauffeurs le long du tracé, et un message aux voyageurs abonnés à la ligne.
      </p>

      <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.35fr)]">
        {/* Lignes */}
        <div className="space-y-3">
          {etats.map(({ ligne, sur, km }) => {
            const niveau = niveauLigne(sur);
            const ouverte = ligne.id === actuel.ligne.id;
            return (
              <div key={ligne.id} className={`overflow-hidden rounded-xl border bg-panel ${ouverte ? "border-lagoon" : "border-line"}`}>
                <button
                  type="button"
                  aria-expanded={ouverte}
                  onClick={() => {
                    setChoisie(ligne.id);
                    setSelection(null);
                    setTexte(null);
                    setEnvoye(null);
                  }}
                  className="flex min-h-[64px] w-full items-center gap-3 px-4 py-3 text-left"
                >
                  <span
                    aria-hidden
                    className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg text-white"
                    style={{ background: COULEUR_LIGNE }}
                  >
                    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                      <rect x="4" y="3" width="16" height="15" rx="3" />
                      <path d="M4 11h16M8 18v3M16 18v3" />
                      <circle cx="8" cy="14.5" r="1" fill="currentColor" />
                      <circle cx="16" cy="14.5" r="1" fill="currentColor" />
                    </svg>
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block font-display text-[15.5px] font-semibold leading-tight">{ligne.nom}</span>
                    <span className="block text-[13px] text-mist-dim">
                      {km} km · {ligne.abonnes} abonnés (exemple)
                    </span>
                  <span
                    className={`mt-1 inline-block rounded-md px-2 py-0.5 text-[12.5px] font-semibold ${
                      niveau === "danger"
                        ? "bg-danger/10 text-danger"
                        : niveau === "surveiller"
                          ? "bg-ochre/10 text-ochre"
                          : "bg-panel-2 text-mist-dim"
                    }`}
                  >
                    {texteEtatLigne(sur)}
                  </span>
                  </span>
                </button>
                {ouverte && (
                  <ol className="border-t border-line">
                    {sur.length === 0 && <li className="px-4 py-3 text-[14px] text-mist-dim">Rien de signalé le long de la ligne.</li>}
                    {sur.map(({ point, km: k }) => (
                      <li
                        key={point.id}
                        className={`flex gap-3 border-b border-line px-4 py-2.5 last:border-b-0 ${
                          selection?.id === point.id ? "bg-lagoon/5" : ""
                        }`}
                      >
                        <span className="w-12 shrink-0 pt-1.5 font-display text-[13px] font-semibold text-mist-dim">km {k}</span>
                        <TypeTile type={point.type} size={30} />
                        <span className="min-w-0 flex-1">
                          <span className="block text-[14px] font-semibold leading-snug">
                            {REPORT_TYPE_LABELS[point.type]}
                            {point.lieu ? ` · ${point.lieu}` : ""}
                          </span>
                          <span className="block text-[12.5px] text-mist-dim">
                            {point.chauffeur ? (
                              <b className="font-semibold text-lagoon">{point.statut}</b>
                            ) : (
                              point.statut
                            )}{" "}
                            · {formatAgeShort(point.depuis)}
                          </span>
                        </span>
                      </li>
                    ))}
                  </ol>
                )}
              </div>
            );
          })}
        </div>

        {/* Carte (en premier sur téléphone : la carte d'abord) */}
        <div className="order-first overflow-hidden rounded-xl border border-line bg-panel lg:order-none">
          <div className="relative h-[320px] lg:h-[460px]">
            <CarteOrganisation
              points={pointsCarte}
              visibles={{ citoyen: true, officiel: true, prive: true }}
              selection={selection?.id ?? null}
              onSelection={setSelection}
              contour={null}
              lignes={traces}
              ligneCadree={actuel.ligne.id}
            />
          </div>
          <p className="border-t border-line px-4 py-2 text-[12.5px] text-mist-dim">
            Trait vert = ligne choisie · rond = habitants · losange = vos chauffeurs · tracé de la RT1 (exemple).
          </p>
        </div>
      </div>

      {/* Informer les voyageurs */}
      <div className="rounded-xl border border-line bg-panel px-4 py-4">
        <div className="flex flex-wrap items-baseline gap-x-3">
          <h2 className="font-display text-[16px] font-semibold">Informer les voyageurs</h2>
          <span className="text-[13px] text-mist-dim">
            {actuel.ligne.nom} · {actuel.ligne.abonnes} abonnés (exemple)
          </span>
        </div>
        <div className="mt-3 grid gap-4 lg:grid-cols-[minmax(0,1.2fr)_minmax(0,1fr)]">
          <div>
            <div className="flex flex-wrap gap-2" role="radiogroup" aria-label="Type de message">
              {MESSAGES_VOYAGEURS.map((m) => (
                <button
                  key={m.id}
                  type="button"
                  role="radio"
                  aria-checked={typeMessage === m.id}
                  onClick={() => {
                    setTypeMessage(m.id);
                    setTexte(null);
                    setEnvoye(null);
                  }}
                  className={`min-h-[44px] rounded-lg border px-3 text-[13.5px] font-semibold ${
                    typeMessage === m.id ? "border-lagoon bg-lagoon/10 text-mist" : "border-line text-mist-dim"
                  }`}
                >
                  {m.label}
                </button>
              ))}
            </div>
            <label className="mt-3 block text-[13.5px] text-mist-dim" htmlFor="message-voyageurs">
              Message (proposé d&apos;après ce qui est signalé ; vous le corrigez)
            </label>
            <textarea
              id="message-voyageurs"
              value={message}
              maxLength={MESSAGE_VOYAGEURS_MAX}
              onChange={(e) => {
                setTexte(e.target.value);
                setEnvoye(null);
              }}
              rows={3}
              className="mt-1 w-full rounded-lg border border-line bg-panel-2 px-3 py-2 text-[15px] leading-relaxed text-mist"
            />
            <div className="mt-2 flex flex-wrap items-center gap-3">
              <button
                type="button"
                onClick={envoyer}
                disabled={message.trim().length < 10}
                className="min-h-[48px] rounded-lg bg-primary px-4 text-[14.5px] font-semibold text-white active:bg-primary-strong disabled:opacity-50"
              >
                Envoyer aux {actuel.ligne.abonnes} voyageurs
              </button>
              <span className="text-[12.5px] text-mist-dim">
                {message.length}/{MESSAGE_VOYAGEURS_MAX} · démonstration : rien n&apos;est envoyé
              </span>
            </div>
            {envoye && (
              <p className="mt-2 text-[14px] font-semibold text-lagoon" role="status">
                Envoyé à {heureNoumea(envoye.envoye_le)} à {envoye.destinataires} voyageurs abonnés à la ligne (démonstration).
              </p>
            )}
          </div>

          {/* Aperçu de la notification sur le téléphone d'un voyageur */}
          <div>
            <p className="text-[13px] text-mist-dim">Ce que reçoit le voyageur</p>
            <div className="mt-1.5 rounded-2xl bg-[#1d2a2e] p-3 text-white shadow-lg">
              <div className="flex items-center gap-2 text-[12px] text-white/70">
                <span aria-hidden className="flex h-5 w-5 items-center justify-center rounded-md bg-[#167F78] text-[11px] font-bold">
                  V
                </span>
                Vigie NC · maintenant
              </div>
              <p className="mt-1.5 text-[14px] font-semibold">Raï · {actuel.ligne.nom}</p>
              <p className="mt-0.5 text-[13.5px] leading-snug text-white/90">{message || "…"}</p>
            </div>
            {envoyes.length > 0 && (
              <div className="mt-3">
                <p className="text-[13px] font-semibold text-mist-dim">Envoyés aujourd&apos;hui</p>
                <ul className="mt-1 space-y-1 text-[13px]">
                  {envoyes.slice(0, 4).map((m) => (
                    <li key={m.id} className="leading-snug">
                      <span className="font-display font-semibold text-lagoon">{heureNoumea(m.envoye_le)}</span> · {m.ligne} ·{" "}
                      {m.destinataires} voyageurs
                    </li>
                  ))}
                </ul>
              </div>
            )}
          </div>
        </div>
      </div>
    </section>
  );
}
