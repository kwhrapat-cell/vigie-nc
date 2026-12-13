// SERVEUR uniquement : fait écrire un rapport du territoire par l'IA puis
// l'enregistre (org_rapport_enregistrer, secret du serveur). En cas
// d'échec, le rapport est noté « échec » : les chiffres restent lisibles.
// Les textes ne sont jamais écrits dans les journaux du serveur.

import { ecrireRapportIa, IA_MODELE_RAPPORT } from "./ia";
import { lireDonnees, type GenreRapport, type TexteRapport } from "./rapport";
import { supabase } from "./supabase";

export async function ecrireEtEnregistrer(
  id: string,
  donneesBrutes: unknown,
  genre: GenreRapport,
): Promise<{ texte: TexteRapport | null; erreur?: string }> {
  const secret = process.env.NOTIF_SECRET;
  if (!supabase || !secret) return { texte: null, erreur: "serveur_non_configure" };
  const donnees = lireDonnees(donneesBrutes);
  const r = donnees ? await ecrireRapportIa(donnees, genre) : ({ ok: false, erreur: "donnees_illisibles" } as const);
  const texte = r.ok ? r.texte : null;
  const { error } = await supabase.rpc("org_rapport_enregistrer", {
    p_secret: secret,
    p_id: id,
    p_texte: texte,
    p_modele: IA_MODELE_RAPPORT,
  });
  if (error) return { texte: null, erreur: "enregistrement_impossible" };
  if (!r.ok) {
    console.warn("rapport", id, r.erreur);
    return { texte: null, erreur: r.erreur };
  }
  return { texte };
}
