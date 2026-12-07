"use client";

// Outils photo sans dépendance (canvas du navigateur), utilisés par
// lib/face-blur.ts et par l'écran Signaler (« photo d'abord ») :
//   - pixellisation irréversible d'une zone ;
//   - floutage des zones données par l'IA (personnes, plaques) ;
//   - petite copie de la photo, en base64, pour l'analyse par l'IA.
// Chargé par import() seulement quand une photo est choisie.

import { agrandirZone, type ZonePhoto } from "./analyse-photo";

const JPEG_QUALITY = 0.82;
// Copie envoyée à l'IA : assez pour reconnaître une inondation ou une
// personne, ~100 Ko au lieu de ~300 (forfaits mobiles, coût de l'analyse).
const ANALYSE_MAX_PX = 1024;
const ANALYSE_QUALITY = 0.72;

export function pixelateRegion(
  ctx: CanvasRenderingContext2D,
  source: HTMLCanvasElement,
  x: number,
  y: number,
  w: number,
  h: number,
) {
  // Floutage par pixellisation : on réduit la zone à quelques pixels puis
  // on la ré-agrandit sans lissage — irréversible, contrairement à un flou
  // gaussien léger qui peut parfois être partiellement inversé.
  const scale = 0.06;
  const small = document.createElement("canvas");
  small.width = Math.max(1, Math.floor(w * scale));
  small.height = Math.max(1, Math.floor(h * scale));
  const sctx = small.getContext("2d");
  if (!sctx) return;
  sctx.drawImage(source, x, y, w, h, 0, 0, small.width, small.height);
  ctx.imageSmoothingEnabled = false;
  ctx.drawImage(small, 0, 0, small.width, small.height, x, y, w, h);
  ctx.imageSmoothingEnabled = true;
}

async function versCanvas(file: Blob, maxPx: number): Promise<HTMLCanvasElement> {
  const bitmap = await createImageBitmap(file);
  const ratio = Math.min(1, maxPx / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.round(bitmap.width * ratio);
  canvas.height = Math.round(bitmap.height * ratio);
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("Contexte canvas indisponible");
  ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();
  return canvas;
}

function versJpeg(canvas: HTMLCanvasElement, qualite: number): Promise<Blob> {
  return new Promise<Blob>((resolve, reject) =>
    canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("Export de l'image échoué"))), "image/jpeg", qualite),
  );
}

/** Pixellise les zones (fractions de l'image, agrandies d'une marge). La photo garde sa taille. */
export async function flouterZones(file: File, zones: ZonePhoto[]): Promise<File> {
  if (zones.length === 0) return file;
  const canvas = await versCanvas(file, Number.POSITIVE_INFINITY);
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("Contexte canvas indisponible");
  for (const brute of zones) {
    const z = agrandirZone(brute);
    const x = Math.floor(z.x * canvas.width);
    const y = Math.floor(z.y * canvas.height);
    const w = Math.ceil(z.largeur * canvas.width);
    const h = Math.ceil(z.hauteur * canvas.height);
    if (w > 0 && h > 0) pixelateRegion(ctx, canvas, x, y, w, h);
  }
  const blob = await versJpeg(canvas, JPEG_QUALITY);
  return new File([blob], "photo.jpg", { type: "image/jpeg" });
}

/** Petite copie JPEG en base64 (sans l'en-tête « data: »), pour l'analyse par l'IA. */
export async function base64PourAnalyse(file: File): Promise<string> {
  const canvas = await versCanvas(file, ANALYSE_MAX_PX);
  const blob = await versJpeg(canvas, ANALYSE_QUALITY);
  const octets = new Uint8Array(await blob.arrayBuffer());
  let binaire = "";
  for (let i = 0; i < octets.length; i += 0x8000) {
    binaire += String.fromCharCode(...octets.subarray(i, i + 0x8000));
  }
  return btoa(binaire);
}
