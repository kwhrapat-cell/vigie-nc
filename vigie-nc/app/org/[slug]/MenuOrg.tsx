"use client";

import Link from "next/link";
import { Logo } from "@/components/ui";

export type Onglet = "tableau" | "situation" | "lignes" | "carte" | "prives" | "public" | "membres" | "reglages";

/**
 * Onglets de l'espace, dans l'ordre du menu. `label` : titre de l'en-tête ;
 * `menu` : menu de gauche ; `court` : onglets du téléphone.
 */
export const ONGLETS: { id: Onglet; label: string; menu: string; court: string }[] = [
  { id: "tableau", label: "Tableau de bord", menu: "Tableau de bord", court: "Tableau" },
  { id: "situation", label: "Point de situation", menu: "Point de situation", court: "Situation" },
  // Lignes d'un transporteur : démonstration SMTI seulement (prévu pour le pilote)
  { id: "lignes", label: "Lignes et voyageurs", menu: "Lignes", court: "Lignes" },
  { id: "carte", label: "Carte", menu: "Carte", court: "Carte" },
  { id: "prives", label: "Signalements privés", menu: "Signalements privés", court: "Privés" },
  { id: "public", label: "Publier pour les habitants", menu: "Publier", court: "Publier" },
  { id: "membres", label: "Membres", menu: "Membres", court: "Membres" },
  { id: "reglages", label: "Réglages", menu: "Réglages", court: "Réglages" },
];

export type DefOnglet = (typeof ONGLETS)[number];

export function estOnglet(v: string): v is Onglet {
  return ONGLETS.some((o) => o.id === v);
}

function Icone({ id }: { id: Onglet }) {
  const p = {
    width: 20,
    height: 20,
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "currentColor",
    strokeWidth: 2,
    strokeLinecap: "round" as const,
    strokeLinejoin: "round" as const,
    "aria-hidden": true,
  };
  switch (id) {
    case "tableau":
      return (
        <svg {...p}>
          <rect x="3" y="3" width="7" height="9" rx="1.5" />
          <rect x="14" y="3" width="7" height="5" rx="1.5" />
          <rect x="14" y="12" width="7" height="9" rx="1.5" />
          <rect x="3" y="16" width="7" height="5" rx="1.5" />
        </svg>
      );
    case "situation":
      return (
        <svg {...p}>
          <path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z" />
          <path d="M14 3v5h5M9 13h6M9 17h4" />
        </svg>
      );
    case "lignes":
      return (
        <svg {...p}>
          <rect x="4" y="3" width="16" height="15" rx="3" />
          <path d="M4 11h16M8 18v3M16 18v3" />
        </svg>
      );
    case "carte":
      return (
        <svg {...p}>
          <path d="M9 4 3 6v14l6-2 6 2 6-2V4l-6 2z" />
          <path d="M9 4v14M15 6v14" />
        </svg>
      );
    case "prives":
      return (
        <svg {...p}>
          <rect x="5" y="11" width="14" height="10" rx="2" />
          <path d="M8 11V8a4 4 0 0 1 8 0v3" />
        </svg>
      );
    case "public":
      return (
        <svg {...p}>
          <path d="M4 10v4l11 5V5z" />
          <path d="M18 9a3 3 0 0 1 0 6" />
        </svg>
      );
    case "membres":
      return (
        <svg {...p}>
          <circle cx="9" cy="8" r="3.5" />
          <path d="M3 20a6 6 0 0 1 12 0M16 4a3.5 3.5 0 0 1 0 7M18 14a6 6 0 0 1 3 6" />
        </svg>
      );
    default:
      return (
        <svg {...p}>
          <circle cx="12" cy="12" r="3" />
          <path d="M12 2v3M12 19v3M4.2 4.2l2.1 2.1M17.7 17.7l2.1 2.1M2 12h3M19 12h3M4.2 19.8l2.1-2.1M17.7 6.3l2.1-2.1" />
        </svg>
      );
  }
}

/**
 * Menu de gauche de l'espace sur ordinateur (dès 960 px), maquette « B ·
 * Administration claire » choisie par Patrice le 10/12/2026.
 */
export function MenuLateral({
  nom,
  sousTitre,
  onglet,
  onOnglet,
  badges,
  liste = ONGLETS,
}: {
  nom: string;
  sousTitre: string;
  liste?: DefOnglet[];
  onglet: Onglet;
  onOnglet: (o: Onglet) => void;
  badges: Partial<Record<Onglet, number>>;
}) {
  return (
    <aside
      aria-label="Menu de l'espace"
      className="sticky top-0 hidden h-screen w-[260px] shrink-0 flex-col border-r border-line bg-panel px-3.5 py-4 lg:flex print:hidden"
    >
      <Link href="/org" aria-label="Mes organisations" className="flex min-h-[44px] items-center gap-2 px-1.5">
        <Logo />
        <span className="rounded-md bg-lagoon px-1.5 py-0.5 text-[12px] font-bold tracking-[0.08em] text-void">PRO</span>
      </Link>

      <Link
        href="/org"
        className="mt-4 flex min-h-[56px] items-center gap-2.5 rounded-xl border border-line bg-panel-2 px-2.5 py-2 hover:border-lagoon/50"
        title="Changer d'espace"
      >
        <span
          aria-hidden
          className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-primary font-display text-[15px] font-bold text-white"
        >
          {nom.trim().charAt(0).toUpperCase() || "?"}
        </span>
        <span className="min-w-0 flex-1 leading-tight">
          <span className="block truncate text-[14px] font-semibold">{nom}</span>
          <span className="block truncate text-[12.5px] text-mist-dim">{sousTitre}</span>
        </span>
      </Link>

      <nav className="mt-4 flex flex-col gap-0.5" aria-label="Sections de l'espace">
        {liste.map((o) => {
          const actif = onglet === o.id;
          const n = badges[o.id] ?? 0;
          return (
            <button
              key={o.id}
              type="button"
              aria-current={actif ? "page" : undefined}
              onClick={() => onOnglet(o.id)}
              className={`flex min-h-[44px] items-center gap-2.5 rounded-lg px-3 text-left text-[14px] ${
                actif ? "bg-lagoon/10 font-semibold text-lagoon" : "text-mist-dim hover:bg-panel-2 hover:text-mist"
              }`}
            >
              <Icone id={o.id} />
              <span className="flex-1 whitespace-nowrap">{o.menu}</span>
              {n > 0 && (
                <span className="min-w-[22px] rounded-full bg-ochre/15 px-1.5 text-center text-[12px] font-bold leading-5 text-ochre">
                  {n}
                </span>
              )}
            </button>
          );
        })}
      </nav>

      <div className="mt-auto px-1.5 pt-4">
        <Link href="/org" className="flex min-h-[44px] items-center text-[13.5px] text-mist-dim underline">
          Mes organisations
        </Link>
      </div>
    </aside>
  );
}

/** Onglets du téléphone et de la tablette (sous 960 px) : deux rangées. */
export function OngletsTelephone({
  onglet,
  onOnglet,
  badges,
  liste = ONGLETS,
}: {
  liste?: DefOnglet[];
  onglet: Onglet;
  onOnglet: (o: Onglet) => void;
  badges: Partial<Record<Onglet, number>>;
}) {
  return (
    <div role="tablist" aria-label="Sections de l'espace" className="mt-4 grid grid-cols-4 gap-1 lg:hidden print:hidden">
      {liste.map((o) => {
        const n = badges[o.id] ?? 0;
        return (
          <button
            key={o.id}
            type="button"
            role="tab"
            aria-selected={onglet === o.id}
            onClick={() => onOnglet(o.id)}
            aria-label={n > 0 ? `${o.label} (${n})` : o.label}
            className={`relative min-h-[44px] rounded-xl border px-0.5 text-[13px] font-semibold whitespace-nowrap ${
              onglet === o.id ? "border-lagoon bg-lagoon/10 text-mist" : "border-line bg-panel text-mist-dim"
            }`}
          >
            {o.court}
            {/* Le nombre en pastille, pour que le libellé tienne sur une ligne */}
            {n > 0 && (
              <span
                aria-hidden
                className="absolute -top-1.5 -right-1 min-w-[20px] rounded-full bg-primary px-1 text-[12px] leading-5 text-white"
              >
                {n}
              </span>
            )}
          </button>
        );
      })}
    </div>
  );
}
