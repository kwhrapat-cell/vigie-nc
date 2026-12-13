// Appelé par la base (pg_cron « vigie-rapports-hebdo », lundi entre 6 h et
// 8 h, heure de Nouméa, toutes les 10 min) : écrit les rapports de la
// semaine dus, 3 au plus par appel (org_rapports_hebdo_preparer).

import { NextResponse } from "next/server";
import { iaConfiguree } from "@/lib/ia";
import { ecrireEtEnregistrer } from "@/lib/rapport-serveur";
import { secretValide } from "@/lib/secret-serveur";
import { supabase } from "@/lib/supabase";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
export const maxDuration = 60;

export async function POST(req: Request) {
  const secret = process.env.NOTIF_SECRET;
  if (!secret || !secretValide(req.headers.get("x-vigie-secret"), secret)) {
    return NextResponse.json({ erreur: "non autorisé" }, { status: 401 });
  }
  if (!supabase || !iaConfiguree) {
    return NextResponse.json({ erreur: "serveur non configuré" }, { status: 503 });
  }
  const { data, error } = await supabase.rpc("org_rapports_hebdo_preparer", { p_secret: secret });
  if (error) {
    return NextResponse.json({ erreur: "base_indisponible" }, { status: 500 });
  }
  const dus = (data ?? []) as { id: string; donnees: unknown }[];
  // En parallèle : 3 rapports au plus, chacun 45 s au plus.
  const resultats = await Promise.all(dus.map((r) => ecrireEtEnregistrer(r.id, r.donnees, "semaine")));
  return NextResponse.json({ rapports: dus.length, ecrits: resultats.filter((r) => r.texte).length });
}
