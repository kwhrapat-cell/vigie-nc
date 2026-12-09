// SERVEUR : limite simple du nombre d'appels par adresse IP (revue de
// sécurité du 09/12/2026), pour les routes /api qui ne passent pas par la
// base (qui a ses propres limites). En mémoire de chaque instance du
// serveur : ça freine un abus en boucle, sans prétendre à l'exactitude.

export type Limiteur = (cle: string, maintenant?: number) => boolean;

/** Vrai si l'appel est accepté : au plus `max` appels par `fenetreMs` et par clé. */
export function creerLimiteur(max: number, fenetreMs: number, clesMax = 5000): Limiteur {
  const appels = new Map<string, number[]>();
  return (cle, maintenant = Date.now()) => {
    const recents = (appels.get(cle) ?? []).filter((t) => maintenant - t < fenetreMs);
    if (recents.length >= max) {
      appels.set(cle, recents);
      return false;
    }
    recents.push(maintenant);
    appels.delete(cle);
    appels.set(cle, recents);
    // Mémoire bornée : on oublie les clés les plus anciennes.
    while (appels.size > clesMax) {
      const premiere = appels.keys().next().value as string;
      appels.delete(premiere);
    }
    return true;
  };
}

/** Adresse IP de l'appelant (en-têtes posés par Vercel). */
export function ipAppelant(req: Request): string {
  const transmise = req.headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  return transmise || req.headers.get("x-real-ip") || "inconnue";
}
