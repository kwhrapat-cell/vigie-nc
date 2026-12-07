// Photo d'abord (/signaler) : le téléphone envoie la photo DÉJÀ préparée
// chez lui (réduite, visages floutés, sans position GPS ni métadonnées), avec
// sa session anonyme. La base vérifie la session et les limites
// (ia_photo_autoriser), puis l'IA propose le type d'événement, une courte
// description et les zones à flouter (lib/ia.ts). Rien n'est gardé : ni la
// photo, ni la réponse, ni rien dans les journaux. En cas d'échec, le
// téléphone propose simplement le choix à la main.

import { NextResponse } from "next/server";
import { analyserPhotoIa, iaConfiguree } from "@/lib/ia";
import { imageValide } from "@/lib/analyse-photo";
import { supabaseAvecJeton } from "@/lib/supabase";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
export const maxDuration = 15;

const ERREURS_BASE: Record<string, number> = {
  connexion_requise: 401,
  photo_ia_heure: 429,
  photo_ia_jour: 429,
  ia_quota: 429,
  ia_coupee: 503,
};

export async function POST(req: Request) {
  if (!iaConfiguree) {
    return NextResponse.json({ erreur: "ia_non_configuree" }, { status: 503 });
  }
  const jeton = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!jeton || jeton.length > 4000) {
    return NextResponse.json({ erreur: "connexion_requise" }, { status: 401 });
  }
  const client = supabaseAvecJeton(jeton);
  if (!client) {
    return NextResponse.json({ erreur: "base_non_configuree" }, { status: 503 });
  }

  let corps: { image?: unknown };
  try {
    corps = (await req.json()) as typeof corps;
  } catch {
    return NextResponse.json({ erreur: "demande_invalide" }, { status: 400 });
  }
  if (!imageValide(corps.image)) {
    return NextResponse.json({ erreur: "image_invalide" }, { status: 400 });
  }

  const { error } = await client.rpc("ia_photo_autoriser");
  if (error) {
    const code = Object.keys(ERREURS_BASE).find((k) => error.message.includes(k));
    return NextResponse.json({ erreur: code ?? "base_indisponible" }, { status: code ? ERREURS_BASE[code] : 500 });
  }

  const r = await analyserPhotoIa(corps.image);
  if (!r.ok) {
    return NextResponse.json({ erreur: r.erreur }, { status: 502 });
  }
  return NextResponse.json(r.analyse);
}
