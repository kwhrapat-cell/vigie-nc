import type { Metadata } from "next";
import { DemoLanceur } from "@/components/DemoLanceur";
import { Logo } from "@/components/ui";
import { DEMO_MONT_DORE, DEMO_PAITA, DEMO_SMTI } from "@/lib/demo";
import { SITE_NAME } from "@/lib/site";

// Démonstrations (lib/demo.ts, lib/demo-pro.ts) : page d'entrée, à ouvrir
// avant une présentation. Rien ne mène ici depuis l'appli.
export const metadata: Metadata = {
  title: `Démonstrations · ${SITE_NAME}`,
  robots: { index: false, follow: false },
};

function Carte({ titre, texte, puces, children }: { titre: string; texte: string; puces: string[]; children: React.ReactNode }) {
  return (
    <section className="rounded-2xl border border-line bg-panel p-4">
      <h2 className="font-display font-semibold text-[19px] leading-tight">{titre}</h2>
      <p className="mt-2 text-[15px] leading-relaxed text-mist">{texte}</p>
      <ul className="mt-3 flex flex-col gap-1.5 text-[14px] leading-relaxed text-mist-dim list-disc pl-5">
        {puces.map((p) => (
          <li key={p}>{p}</li>
        ))}
      </ul>
      <div className="mt-4">{children}</div>
    </section>
  );
}

export default function DemoPage() {
  return (
    <main className="min-h-[100dvh] flex flex-col px-5 pt-8 pb-10">
      <Logo />
      <h1 className="mt-8 font-display font-semibold text-[24px] leading-tight">Démonstrations</h1>
      <p className="mt-3 text-[15.5px] leading-relaxed text-mist">
        Des scénarios fictifs pour présenter Vigie NC : une matinée de fortes pluies, des signalements à différents
        niveaux de fiabilité, des points « Vérifié » marqués « (exemple) ».
      </p>
      <ul className="mt-4 flex flex-col gap-2 text-[14.5px] leading-relaxed text-mist-dim list-disc pl-5">
        <li>Tout reste dans cet onglet : rien n&apos;est envoyé ni enregistré, et la vraie carte ne change pas.</li>
        <li>On peut tout essayer (publier, vérifier, annoncer) : tout disparaît en quittant ou en rechargeant.</li>
        <li>Pour quitter : « Quitter » dans le bandeau du haut, ou ferme l&apos;onglet.</li>
      </ul>

      <div className="mt-6 flex flex-col gap-4">
        <Carte
          titre="Mairie de Païta · espace Pro"
          texte="Le tableau de bord de la commune pendant de fortes pluies : ce que signalent les habitants, ce qu'il faut vérifier, le point de situation pour le maire."
          puces={[
            "Vérifier un signalement d'habitant et le publier « Vérifié · Ville de Païta (exemple) ».",
            "Publier une annonce pour les habitants de la commune.",
            "« Voir côté habitants » : ce que voit la population, tout de suite.",
            "Point de situation à imprimer ou enregistrer en PDF.",
          ]}
        >
          <DemoLanceur id={DEMO_PAITA} libelle="Lancer la démo Païta" />
        </Carte>
        <Carte
          titre="SMTI · réseau Raï · espace Pro"
          texte="Les lignes Nouméa → Bourail et Nouméa → La Tontouta : ce qui est signalé le long du tracé, les remontées des chauffeurs, un message aux voyageurs."
          puces={[
            "Perturbations sur chaque ligne, dans l'ordre de la route (km).",
            "Remontées des chauffeurs : privées, seuls vos membres les voient.",
            "Informer les voyageurs abonnés à une ligne (prévu pour le pilote).",
          ]}
        >
          <DemoLanceur id={DEMO_SMTI} libelle="Lancer la démo SMTI" />
        </Carte>
        <Carte
          titre="Mont-Dore · appli des habitants"
          texte="L'appli gratuite vue par un habitant du Mont-Dore, position simulée à Boulari."
          puces={[
            "Signaler, confirmer ou dire « C'est terminé » pour montrer les gestes.",
            "Les alertes, le trajet favori et la modération ne fonctionnent pas pendant la démo.",
          ]}
        >
          <DemoLanceur id={DEMO_MONT_DORE} libelle="Lancer la démo Mont-Dore" />
        </Carte>
      </div>
    </main>
  );
}
