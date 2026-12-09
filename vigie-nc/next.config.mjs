// En-têtes de sécurité. La politique d'images (CSP img-src) n'autorise que
// l'appli, les photos de NOTRE projet Supabase et les fonds de carte : une
// image posée par quelqu'un sur son propre serveur ne s'affiche pas (elle
// pourrait servir à relever l'adresse IP de chaque personne qui ouvre une
// fiche). À compléter si un nouveau fond de carte est ajouté.
const supabaseHost = (() => {
  try {
    return new URL(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "").host;
  } catch {
    return "";
  }
})();

const imageSources = [
  "'self'",
  "data:",
  "blob:",
  supabaseHost && `https://${supabaseHost}`,
  "https://tile.openstreetmap.org",
  "https://server.arcgisonline.com",
  "https://api.maptiler.com",
]
  .filter(Boolean)
  .join(" ");

// Sites extérieurs que le TÉLÉPHONE contacte (revue de sécurité du
// 09/12/2026). Tout le reste est bloqué par le navigateur : un script glissé
// dans la page ne pourrait ni se charger depuis ailleurs, ni envoyer des
// données vers un autre serveur. À compléter si l'appli contacte un nouveau
// site (sinon il sera bloqué : voir la console du navigateur).
const fondsDeCarte = ["https://tile.openstreetmap.org", "https://server.arcgisonline.com", "https://api.maptiler.com"];
const enDev = process.env.NODE_ENV === "development";
const sources = {
  "default-src": ["'self'"],
  // 'unsafe-inline' : Next.js écrit ses propres petits scripts dans la page.
  // 'wasm-unsafe-eval' : floutage des visages (MediaPipe, WebAssembly).
  // Cloudflare : captcha Turnstile. jsDelivr : secours du floutage.
  "script-src": [
    "'self'",
    "'unsafe-inline'",
    "'wasm-unsafe-eval'",
    ...(enDev ? ["'unsafe-eval'"] : []),
    "https://challenges.cloudflare.com",
    "https://cdn.jsdelivr.net",
  ],
  "style-src": ["'self'", "'unsafe-inline'"],
  "img-src": [imageSources],
  "font-src": ["'self'", "data:"],
  "connect-src": [
    "'self'",
    supabaseHost && `https://${supabaseHost}`,
    supabaseHost && `wss://${supabaseHost}`,
    ...fondsDeCarte,
    "https://nominatim.openstreetmap.org",
    "https://cdn.jsdelivr.net",
    "https://storage.googleapis.com",
    "https://challenges.cloudflare.com",
  ],
  // Captcha et vignette de vigilance de Météo-France.
  "frame-src": ["https://challenges.cloudflare.com", "https://meteo.nc"],
  "worker-src": ["'self'", "blob:"],
  "media-src": ["'self'", "blob:", "data:"],
  "manifest-src": ["'self'"],
  "frame-ancestors": ["'none'"],
  "object-src": ["'none'"],
  "base-uri": ["'self'"],
  "form-action": ["'self'"],
};
const politique = Object.entries(sources)
  .map(([cle, valeurs]) => `${cle} ${valeurs.filter(Boolean).join(" ")}`)
  .concat(enDev ? [] : ["upgrade-insecure-requests"])
  .join("; ");

export const securityHeaders = [
  { key: "Content-Security-Policy", value: politique },
  // HTTPS obligatoire pendant un an : le téléphone refuse ensuite toute
  // version non chiffrée du site (même si quelqu'un tape http://).
  { key: "Strict-Transport-Security", value: "max-age=31536000; includeSubDomains" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(self), geolocation=(self), microphone=(), payment=(), usb=()" },
];

/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  // Pas d'en-tête « X-Powered-By: Next.js » (ne pas annoncer l'outil utilisé).
  poweredByHeader: false,
  // L'ancienne adresse renvoie vers le nom de domaine (liens et QR codes
  // déjà partagés). Sauf le service worker et /api : les notifications
  // activées sur l'ancienne adresse continuent d'arriver.
  async redirects() {
    const host = [{ type: "host", value: "vigie-nc.vercel.app" }];
    return [
      { source: "/", has: host, destination: "https://vigie-nc.com/", permanent: false },
      {
        source: "/:path((?!api/|sw\\.js).*)",
        has: host,
        destination: "https://vigie-nc.com/:path",
        permanent: false,
      },
    ];
  },
  // Le service worker (notifications) ne doit jamais rester en cache :
  // une nouvelle version doit être prise en compte tout de suite.
  async headers() {
    return [
      { source: "/:path*", headers: securityHeaders },
      // Outil de floutage : le chemin contient la version. Une semaine
      // seulement (pas « immuable ») : une adresse introuvable ne doit pas
      // rester un an en mémoire dans le téléphone.
      {
        source: "/mediapipe/:path*",
        headers: [{ key: "Cache-Control", value: "public, max-age=604800" }],
      },
      {
        source: "/sw.js",
        headers: [
          { key: "Cache-Control", value: "no-cache, no-store, must-revalidate" },
          { key: "Service-Worker-Allowed", value: "/" },
        ],
      },
    ];
  },
};

export default nextConfig;
