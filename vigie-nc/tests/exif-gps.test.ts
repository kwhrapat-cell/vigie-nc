// Vigie NC Organisations : position GPS d'une photo (lib/exif-gps.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { lirePositionPhoto } from "../lib/exif-gps";

type Dms = [number, number, number];

/** Fabrique un petit JPEG avec un bloc EXIF contenant une position GPS. */
function jpegAvecGps(lat: Dms, latRef: string, lng: Dms, lngRef: string, petitBout = false): Uint8Array {
  // TIFF : en-tête (8) + IFD0 (2 + 12 + 4) + IFD GPS (2 + 4×12 + 4) + 2 × 3 rationnels (48)
  const ifd0 = 8;
  const gps = ifd0 + 18;
  const donnees = gps + 2 + 4 * 12 + 4;
  const tiff = new DataView(new ArrayBuffer(donnees + 48));
  const le = petitBout;
  tiff.setUint16(0, le ? 0x4949 : 0x4d4d);
  tiff.setUint16(2, 42, le);
  tiff.setUint32(4, ifd0, le);
  tiff.setUint16(ifd0, 1, le);
  tiff.setUint16(ifd0 + 2, 0x8825, le);
  tiff.setUint16(ifd0 + 4, 4, le);
  tiff.setUint32(ifd0 + 6, 1, le);
  tiff.setUint32(ifd0 + 10, gps, le);
  tiff.setUint16(gps, 4, le);
  const entree = (i: number, tag: number, type: number, n: number) => {
    const e = gps + 2 + i * 12;
    tiff.setUint16(e, tag, le);
    tiff.setUint16(e + 2, type, le);
    tiff.setUint32(e + 4, n, le);
    return e + 8;
  };
  tiff.setUint8(entree(0, 1, 2, 2), latRef.charCodeAt(0));
  tiff.setUint32(entree(1, 2, 5, 3), donnees, le);
  tiff.setUint8(entree(2, 3, 2, 2), lngRef.charCodeAt(0));
  tiff.setUint32(entree(3, 4, 5, 3), donnees + 24, le);
  [...lat, ...lng].forEach((v, k) => {
    tiff.setUint32(donnees + k * 8, Math.round(v * 100), le);
    tiff.setUint32(donnees + k * 8 + 4, 100, le);
  });
  const t = new Uint8Array(tiff.buffer);
  const app1 = 2 + 6 + t.length;
  const out = new Uint8Array(2 + 2 + app1 + 4);
  out.set([0xff, 0xd8, 0xff, 0xe1, app1 >> 8, app1 & 0xff, 0x45, 0x78, 0x69, 0x66, 0, 0], 0);
  out.set(t, 12);
  out.set([0xff, 0xda, 0, 2], 12 + t.length);
  return out;
}

test("position d'une photo prise à Païta (ordre Motorola et Intel)", () => {
  for (const petitBout of [false, true]) {
    const p = lirePositionPhoto(jpegAvecGps([22, 8, 24], "S", [166, 21, 36], "E", petitBout));
    assert.ok(p);
    assert.ok(Math.abs(p.lat - -22.14) < 1e-6, String(p.lat));
    assert.ok(Math.abs(p.lng - 166.36) < 1e-6, String(p.lng));
  }
});

test("pas de position : null, sans erreur", () => {
  assert.equal(lirePositionPhoto(new Uint8Array([0x89, 0x50, 0x4e, 0x47])), null); // PNG
  assert.equal(lirePositionPhoto(new Uint8Array([0xff, 0xd8, 0xff, 0xda, 0, 2])), null); // JPEG sans EXIF
  assert.equal(lirePositionPhoto(new Uint8Array(0)), null);
  // 0,0 : téléphone sans position
  assert.equal(lirePositionPhoto(jpegAvecGps([0, 0, 0], "N", [0, 0, 0], "E")), null);
  // référence inconnue
  assert.equal(lirePositionPhoto(jpegAvecGps([22, 0, 0], "X", [166, 0, 0], "E")), null);
});

test("fichier coupé au milieu de l'EXIF : null", () => {
  const j = jpegAvecGps([22, 8, 24], "S", [166, 21, 36], "E");
  for (const n of [6, 20, 40, 70, 100]) assert.equal(lirePositionPhoto(j.slice(0, n)), null);
});
