// Espaces /org : l'agent a une photo SANS position GPS. Le téléphone envoie
// une copie réduite (sans métadonnées) avec le jeton de son compte d'espace
// et l'identifiant de l'espace. La base vérifie le rôle, l'abonnement et
// les limites (org_ia_lieu_autoriser, migration 16), puis l'IA relève les
// noms écrits sur la photo (lib/ia.ts, lireLieuPhotoIa). Aucune position
// n'est renvoyée : le téléphone cherche ces noms sur OpenStreetMap et
// l'agent choisit. Rien n'est gardé (ni photo, ni réponse).

import { NextResponse } from "next/server";
import { iaConfiguree, lireLieuPhotoIa } from "@/lib/ia";
import { imageValide } from "@/lib/analyse-photo";
import { supabaseAvecJeton } from "@/lib/supabase";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";
export const maxDuration = 15;

const ERREURS_BASE: Record<string, number> = {
  compte_requis: 401,
  acces_refuse: 403,
  abonnement_inactif: 402,
  lieu_ia_heure: 429,
  lieu_ia_jour: 429,
  ia_quota: 429,
  ia_coupee: 503,
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function POST(req: Request) {
  if (!iaConfiguree) {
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

  let corps: { org?: unknown; image?: unknown };
  try {
    corps = (await req.json()) as typeof corps;
  } catch {
    return NextResponse.json({ erreur: "demande_invalide" }, { status: 400 });
  }
  if (typeof corps.org !== "string" || !UUID.test(corps.org)) {
    return NextResponse.json({ erreur: "demande_invalide" }, { status: 400 });
  }
  if (!imageValide(corps.image)) {
    return NextResponse.json({ erreur: "image_invalide" }, { status: 400 });
  }

  const { error } = await client.rpc("org_ia_lieu_autoriser", { p_org: corps.org });
  if (error) {
    const code = Object.keys(ERREURS_BASE).find((k) => error.message.includes(k));
    return NextResponse.json({ erreur: code ?? "base_indisponible" }, { status: code ? ERREURS_BASE[code] : 500 });
  }

  const r = await lireLieuPhotoIa(corps.image);
  if (!r.ok) {
    // Le détail (délai, refus…) reste côté serveur.
    console.warn("lieu-photo", r.erreur);
    return NextResponse.json({ erreur: "ia_indisponible" }, { status: 502 });
  }
  return NextResponse.json({ indices: r.indices });
}
