// Vigie NC Organisations : position GPS écrite dans une photo JPEG (EXIF),
// pour poser le point d'une intervention sans chercher sur la carte
// (décision de Patrice du 13/12/2026). Lue SUR LE TÉLÉPHONE : la photo n'est
// envoyée nulle part. Logique pure, sans dépendance : testée dans
// tests/exif-gps.test.ts.

export interface PositionPhoto {
  lat: number;
  lng: number;
}

/** On ne lit que le début du fichier : l'EXIF est toujours au début d'un JPEG. */
export const EXIF_OCTETS_MAX = 256 * 1024;

const TAG_GPS_IFD = 0x8825;
const TAG_LAT_REF = 0x0001;
const TAG_LAT = 0x0002;
const TAG_LNG_REF = 0x0003;
const TAG_LNG = 0x0004;

/**
 * Position GPS d'une photo JPEG, ou null (pas un JPEG, pas d'EXIF, pas de
 * GPS, valeurs absurdes). Ne lève jamais d'erreur.
 */
export function lirePositionPhoto(octets: ArrayBuffer | Uint8Array): PositionPhoto | null {
  try {
    const u8 = octets instanceof Uint8Array ? octets : new Uint8Array(octets);
    const v = new DataView(u8.buffer, u8.byteOffset, u8.byteLength);
    if (v.byteLength < 4 || v.getUint16(0) !== 0xffd8) return null;
    let p = 2;
    while (p + 4 <= v.byteLength) {
      if (v.getUint8(p) !== 0xff) return null;
      const marqueur = v.getUint8(p + 1);
      if (marqueur === 0xda || marqueur === 0xd9) return null; // début de l'image : plus d'EXIF
      const longueur = v.getUint16(p + 2);
      if (longueur < 2) return null;
      if (marqueur === 0xe1 && p + 10 <= v.byteLength && v.getUint32(p + 4) === 0x45786966 /* "Exif" */) {
        return lireTiff(v, p + 10, Math.min(v.byteLength, p + 2 + longueur));
      }
      p += 2 + longueur;
    }
    return null;
  } catch {
    return null;
  }
}

function lireTiff(v: DataView, debut: number, fin: number): PositionPhoto | null {
  const ordre = v.getUint16(debut);
  const le = ordre === 0x4949 ? true : ordre === 0x4d4d ? false : null;
  if (le === null) return null;
  const u16 = (o: number) => v.getUint16(debut + o, le);
  const u32 = (o: number) => v.getUint32(debut + o, le);
  const dansTiff = (o: number, n: number) => o >= 0 && debut + o + n <= fin;
  if (!dansTiff(4, 4)) return null;

  // IFD0 : chercher le pointeur vers les données GPS
  const ifd0 = u32(4);
  if (!dansTiff(ifd0, 2)) return null;
  let gps: number | null = null;
  const n0 = u16(ifd0);
  for (let i = 0; i < n0; i++) {
    const e = ifd0 + 2 + i * 12;
    if (!dansTiff(e, 12)) return null;
    if (u16(e) === TAG_GPS_IFD) gps = u32(e + 8);
  }
  if (gps === null || !dansTiff(gps, 2)) return null;

  let latRef = "", lngRef = "";
  let lat: number | null = null, lng: number | null = null;
  const ng = u16(gps);
  for (let i = 0; i < ng; i++) {
    const e = gps + 2 + i * 12;
    if (!dansTiff(e, 12)) return null;
    const tag = u16(e);
    if (tag === TAG_LAT_REF || tag === TAG_LNG_REF) {
      const c = String.fromCharCode(v.getUint8(debut + e + 8));
      if (tag === TAG_LAT_REF) latRef = c;
      else lngRef = c;
    } else if (tag === TAG_LAT || tag === TAG_LNG) {
      // 3 rationnels (degrés, minutes, secondes), type 5, données hors de l'entrée
      if (u16(e + 2) !== 5 || u32(e + 4) !== 3) continue;
      const o = u32(e + 8);
      if (!dansTiff(o, 24)) return null;
      const r = (k: number) => {
        const den = u32(o + k * 8 + 4);
        return den === 0 ? NaN : u32(o + k * 8) / den;
      };
      const val = r(0) + r(1) / 60 + r(2) / 3600;
      if (tag === TAG_LAT) lat = val;
      else lng = val;
    }
  }
  if (lat === null || lng === null || !Number.isFinite(lat) || !Number.isFinite(lng)) return null;
  if (latRef === "S") lat = -lat;
  else if (latRef !== "N") return null;
  if (lngRef === "W") lng = -lng;
  else if (lngRef !== "E") return null;
  if (Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  // 0,0 : appareil sans position (valeur par défaut de certains téléphones)
  if (lat === 0 && lng === 0) return null;
  return { lat, lng };
}
