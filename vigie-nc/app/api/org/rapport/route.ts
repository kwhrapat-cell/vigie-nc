// Espaces /org : un membre (propriétaire, admin, opérateur) demande un
// rapport du territoire (« Point de situation » des 6 dernières heures, ou
// la semaine). La base vérifie tout et calcule les chiffres
// (org_rapport_demander, migration 17) ; l'IA les met en phrases.

import { NextResponse } from "next/server";
import { iaConfiguree } from "@/lib/ia";
import { ecrireEtEnregistrer } from "@/lib/rapport-serveur";
import { supabaseAvecJeton } from "@/lib/supabase";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
export const maxDuration = 60;

const ERREURS_BASE: Record<string, number> = {
  compte_requis: 401,
  acces_refuse: 403,
  abonnement_inactif: 402,
  formule_pro_requise: 402,
  territoire_requis: 400,
  genre_invalide: 400,
  rapport_en_cours: 429,
  trop_de_rapports: 429,
  ia_quota: 429,
  ia_coupee: 503,
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function POST(req: Request) {
  if (!iaConfiguree || !process.env.NOTIF_SECRET) {
    return NextResponse.json({ erreur: "ia_non_configuree" }, { status: 503 });
  }
  const jeton = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!jeton || jeton.length > 4000) {
    return NextResponse.json({ erreur: "compte_requis" }, { status: 401 });
  }
  const client = supabaseAvecJeton(jeton);
  if (!client) {
    return NextResponse.json({ erreur: "base_non_configuree" }, { status: 503 });
  }

  let corps: { org?: unknown; genre?: unknown };
  try {
    corps = (await req.json()) as typeof corps;
  } catch {
    return NextResponse.json({ erreur: "demande_invalide" }, { status: 400 });
  }
  if (typeof corps.org !== "string" || !UUID.test(corps.org) || (corps.genre !== "semaine" && corps.genre !== "situation")) {
    return NextResponse.json({ erreur: "demande_invalide" }, { status: 400 });
  }

  const { data, error } = await client.rpc("org_rapport_demander", { p_org: corps.org, p_genre: corps.genre });
  if (error) {
    const code = Object.keys(ERREURS_BASE).find((k) => error.message.includes(k));
    return NextResponse.json({ erreur: code ?? "base_indisponible" }, { status: code ? ERREURS_BASE[code] : 500 });
  }
  const d = data as { id: string; donnees: unknown };
  const r = await ecrireEtEnregistrer(d.id, d.donnees, corps.genre);
  // Même sans texte, le rapport existe (chiffres) : l'écran relit la liste.
  return NextResponse.json({ id: d.id, ecrit: r.texte !== null });
}
