#!/usr/bin/env python3
"""Hangneigung aus Laserdaten für die Ausgabe "eigen": 10-m-Felder, fest in die App eingebaut.

  eigen_gelaende.py rechne <zwischenspeicher>   Höhendaten holen und rechnen -> edition/eigen/gelaende/<gebiet>.json.gz
                                                (braucht numpy und rasterio; nur bei neuem Gebiet oder neuen Daten)
  eigen_gelaende.py paket                       daraus die Ressourcen für monkeyc -> edition/eigen/gen/ (nur Python)

Quelle: ALS DTM, © Bundesamt für Eich- und Vermessungswesen (BEV), CC BY 4.0, 1 m, bearbeitet. Bodenmodell ohne Wald, ohne Schnee.
Rechnung: Mittel der Höhen je 10-m-Feld, daraus die Neigung nach Horn (Nachbarfelder im Abstand 10 m), ohne Zuschlag.
Auslauf (grau) wie server/terrain.py, auf einem 20-m-Raster. Jenseits der Grenze fehlen Laserdaten: Dort bleibt die Karte
leer ("keine Daten"), nur für den Auslauf von dort zählen die Höhen aus dem Copernicus-Modell.

Gitter: x = (lon - lon0) * kx, y = (lat - lat0) * ky, Felder ab der Südwestecke. Stufen 10, 20, 40 m; ab 20 m zählt das
steilste der vier Felder, eine Lücke bleibt eine Lücke. Kacheln 80 x 80 Felder (unter 8 KB, sonst warnt monkeyc), Zeilen Süd->Nord.
Zeichen = 35 + Wert: 0..60 Neigung (mehr = 60), 61..90 Neigung 0..29 im Auslauf, 91 keine Daten.
Höhen (Stufen 5, 6, 7) für Höhenlinien und Exposition: Mittel über 20, 40, 80 m, Kacheln 60 x 60, je Feld zwei Zeichen
35 + (Höhe+1) / 90 und 35 + (Höhe+1) % 90, 0 = keine Daten.
"""
import gzip
import json
import math
import os
import shutil
import sys

GEBIET = "leutasch"
LAT0, LON0, NX, NY = 47.31, 10.985, 20, 16   # Südwestecke, Größe in km
STEP, T, LEVELS = 10, 80, 3
KM = 1000 // STEP
TH, STUFE_H = 60, 5
PAD = 60                                     # Rand in Feldern für den Auslauf
STAND = "20250915"
BEV = "https://data.bev.gv.at/download/ALS/DTM/" + STAND + "/ALS_DTM_CRS3035RES50000mN%dE%d.tif"
GLO = "https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N47_00_E%03d_00_DEM/Copernicus_DSM_COG_10_N47_00_E%03d_00_DEM.tif"
RELEASE, ALPHA, REACH = 30, 24, 400          # wie server/terrain.py
NODATA = 91
HIER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "edition", "eigen")


def metre(lat):
    """Meter je Grad (Breite, Länge) auf dem Ellipsoid."""
    p = math.radians(lat)
    return (111132.95 - 559.85 * math.cos(2 * p) + 1.175 * math.cos(4 * p),
            111412.84 * math.cos(p) - 93.5 * math.cos(3 * p))


KY, KX = metre(LAT0 + NY * 500 / 111190)


def hoehen(cache):
    """(laser, ersatz): Höhen je 10-m-Feld samt Rand, Zeilen Süd->Nord; laser mit NaN, wo er fehlt."""
    import numpy as np
    import rasterio
    from rasterio.transform import Affine
    from rasterio.warp import Resampling, reproject, transform_bounds
    from rasterio.windows import from_bounds
    w, h = NX * KM + 2 * PAD, NY * KM + 2 * PAD
    west, north = LON0 - PAD * STEP / KX, LAT0 + (NY * KM + PAD) * STEP / KY
    ziel = Affine(STEP / KX, 0, west, 0, -STEP / KY, north)
    b = transform_bounds(4326, 3035, west, LAT0 - PAD * STEP / KY, west + w * STEP / KX, north, densify_pts=50)
    summe = np.zeros((h, w), "f4")
    anteil = np.zeros((h, w), "f4")
    os.makedirs(cache, exist_ok=True)
    for e in range(int(b[0] // 50000) * 50000, int(b[2]) + 1, 50000):
        for n in range(int(b[1] // 50000) * 50000, int(b[3]) + 1, 50000):
            f = os.path.join(cache, "%s_%d_%d.npz" % (STAND, n, e))
            if not os.path.exists(f):
                with rasterio.open(BEV % (n, e), overview_level=0) as src:   # Übersicht 2 m reicht für das 10-m-Mittel
                    q = [max(b[0], e) - 20, max(b[1], n) - 20, min(b[2], e + 50000) + 20, min(b[3], n + 50000) + 20]
                    win = from_bounds(*q, src.transform).round_offsets().round_lengths().intersection(
                        rasterio.windows.Window(0, 0, src.width, src.height))
                    print("lade", n, e, win, flush=True)
                    np.savez(f, z=src.read(1, window=win), t=np.array(src.window_transform(win))[:6], nd=src.nodata)
            d = np.load(f)
            z, tr = d["z"], Affine(*d["t"])
            ok = (z != d["nd"]) & np.isfinite(z) & (z > -100)
            # Kacheln überlappen am Rand um eine Zeile: Wert und Anteil getrennt mitteln, dann teilen
            for quelle, ergebnis in ((np.where(ok, z, 0), summe), (ok.astype("f4"), anteil)):
                teil = np.zeros((h, w), "f4")
                reproject(quelle.astype("f4"), teil, src_transform=tr, src_crs=3035, dst_transform=ziel, dst_crs=4326,
                          resampling=Resampling.average, init_dest_nodata=False)
                gueltig = np.zeros((h, w), "f4")
                reproject(np.ones_like(z, "f4"), gueltig, src_transform=tr, src_crs=3035, dst_transform=ziel, dst_crs=4326,
                          resampling=Resampling.average)
                neu = (gueltig > 0) & (ergebnis == 0)
                ergebnis[neu] = teil[neu]
    laser = np.where(anteil > 0.98, summe / np.maximum(anteil, 1e-6), np.nan)[::-1]
    ersatz = np.full((h, w), np.nan, "f4")
    for lo in range(int(west), int(west + w * STEP / KX) + 1):
        with rasterio.open(GLO % (lo, lo)) as src:
            teil = np.full((h, w), np.nan, "f4")
            win = from_bounds(max(west - .01, lo), LAT0 - .02, min(west + w * STEP / KX + .01, lo + 1), north + .01, src.transform)
            reproject(src.read(1, window=win), teil, src_transform=src.window_transform(win), src_crs=4326,
                      dst_transform=ziel, dst_crs=4326, resampling=Resampling.bilinear, dst_nodata=np.nan)
            ersatz = np.where(np.isnan(ersatz), teil, ersatz)
    return laser, ersatz[::-1]


def horn(z, step):
    """(Neigung in Grad, Azimut der Falllinie); NaN, wo ein Nachbar fehlt, und am Rand."""
    import numpy as np
    s = np.full(z.shape, np.nan, "f4")
    az = s.copy()
    sw, su, so = z[:-2, :-2], z[:-2, 1:-1], z[:-2, 2:]
    we, mi, os_ = z[1:-1, :-2], z[1:-1, 1:-1], z[1:-1, 2:]
    nw, no, ne = z[2:, :-2], z[2:, 1:-1], z[2:, 2:]
    gx = ((so + 2 * os_ + ne) - (sw + 2 * we + nw)) / (8 * step)
    gy = ((nw + 2 * no + ne) - (sw + 2 * su + so)) / (8 * step)
    s[1:-1, 1:-1] = np.where(np.isnan(mi), np.nan, np.degrees(np.arctan(np.hypot(gx, gy))))
    az[1:-1, 1:-1] = np.degrees(np.arctan2(-gx, -gy)) % 360
    return s, az


def auslauf(z20):
    """Felder, die Schnee von einem Hang ab 30° erreichen kann: Regeln wie _flows_to in server/terrain.py."""
    import numpy as np
    s, az = horn(z20, 2 * STEP)
    az = np.floor((az + 22.5) / 45) % 8 * 45
    los = s >= RELEASE
    aus = np.zeros(z20.shape, bool)
    r = REACH // (2 * STEP)
    h, w = z20.shape
    tana = math.tan(math.radians(ALPHA))
    for dj in range(-r, r + 1):
        for di in range(-r, r + 1):
            d = math.hypot(dj, di)
            if d == 0 or d > r:
                continue
            # Quelle q, Ziel q + (dj, di): beides als Ausschnitt
            q = (slice(max(0, -dj), h - max(0, dj)), slice(max(0, -di), w - max(0, di)))

            def bei(a, tj, ti):
                return a[q[0].start + tj:q[0].stop + tj, q[1].start + ti:q[1].stop + ti]
            richtung = math.degrees(math.atan2(di, dj)) % 360
            ok = los[q] & (np.abs((richtung - az[q] + 180) % 360 - 180) <= 67.5)
            ok &= z20[q] - bei(z20, dj, di) >= tana * d * 2 * STEP
            if not ok.any():
                continue
            n = max(abs(dj), abs(di))
            tief = z20[q].copy()
            for t in range(1, n):
                zz = bei(z20, round(dj * t / n), round(di * t / n))
                ok &= zz <= tief + 5
                tief = np.minimum(tief, zz)
            bei(aus, dj, di)[:] |= ok
    return aus


def rechne(cache):
    import numpy as np
    laser, ersatz = hoehen(cache)
    s, _ = horn(laser, STEP)
    voll = np.where(np.isnan(laser), ersatz, laser)
    h, w = voll.shape
    z20 = voll.reshape(h // 2, 2, w // 2, 2).mean(axis=(1, 3))
    grau = auslauf(z20).repeat(2, 0).repeat(2, 1)
    innen = (slice(PAD, -PAD), slice(PAD, -PAD))
    s, grau = s[innen], grau[innen]
    v = np.where(np.isnan(s), NODATA, np.minimum(np.rint(np.nan_to_num(s)), 60)).astype(int)
    v = np.where(grau & (v < 30), v + 61, v)
    np.savez(os.path.join(cache, "ergebnis.npz"), v=v, laser=laser[innen])
    kacheln = {}
    for lv in range(LEVELS):
        if lv:
            j, i = v.shape
            v = np.pad(v, ((0, j % 2), (0, i % 2)), constant_values=NODATA)
            vier = v.reshape(v.shape[0] // 2, 2, v.shape[1] // 2, 2)
            neig = np.where(vier >= 61, vier - 61, vier).max(axis=(1, 3))
            g = ((vier >= 61) & (vier < NODATA)).any(axis=(1, 3))
            v = np.where((vier == NODATA).any(axis=(1, 3)), NODATA, np.where(g & (neig < 30), neig + 61, neig))
        ny, nx = -(-v.shape[0] // T), -(-v.shape[1] // T)
        f = np.pad(v, ((0, ny * T - v.shape[0]), (0, nx * T - v.shape[1])), constant_values=NODATA)
        for ty in range(ny):
            for tx in range(nx):
                k = f[ty * T:(ty + 1) * T, tx * T:(tx + 1) * T]
                if (k != NODATA).any():
                    kacheln["%d_%d_%d" % (lv, ty, tx)] = (k + 35).astype("u1").tobytes().decode("ascii")
    hoehe = laser[innen]
    for lv in range(LEVELS):
        a = hoehe[:hoehe.shape[0] // 2 * 2, :hoehe.shape[1] // 2 * 2]
        hoehe = a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2).mean(axis=(1, 3))   # eine Lücke bleibt eine Lücke
        q = np.where(np.isnan(hoehe), 0, np.rint(np.nan_to_num(hoehe)) + 1).astype(int)
        ny, nx = -(-q.shape[0] // TH), -(-q.shape[1] // TH)
        q = np.pad(q, ((0, ny * TH - q.shape[0]), (0, nx * TH - q.shape[1])))
        for ty in range(ny):
            for tx in range(nx):
                k = q[ty * TH:(ty + 1) * TH, tx * TH:(tx + 1) * TH]
                if k.any():
                    kacheln["%d_%d_%d" % (STUFE_H + lv, ty, tx)] = (np.stack([k // 90, k % 90], -1) + 35).astype("u1").tobytes().decode("ascii")
    kopf = {"lat0": LAT0, "lon0": LON0, "kx": round(KX, 3), "ky": round(KY, 3), "nx": NX, "ny": NY, "stand": STAND,
            "quelle": "ALS DTM, © BEV, CC BY 4.0, bearbeitet; Auslauf jenseits der Grenze: Copernicus DEM GLO-30"}
    os.makedirs(os.path.join(HIER, "gelaende"), exist_ok=True)
    ziel = os.path.join(HIER, "gelaende", GEBIET + ".json.gz")
    with open(ziel, "wb") as f, gzip.GzipFile(fileobj=f, mode="wb", mtime=0, filename="") as g:
        g.write(json.dumps({"kopf": kopf, "kacheln": kacheln}, ensure_ascii=False).encode())
    print(len(kacheln), "Kacheln", os.path.getsize(ziel), "Bytes")


def paket():
    with gzip.open(os.path.join(HIER, "gelaende", GEBIET + ".json.gz")) as f:
        d = json.load(f)
    k, kacheln = d["kopf"], d["kacheln"]
    gen = os.path.join(HIER, "gen")
    shutil.rmtree(gen, ignore_errors=True)
    os.makedirs(os.path.join(gen, "resources", "g"))
    xml, faelle = [], {}
    kacheln = {k: g for k, g in kacheln.items() if k.split("_")[0] in ("0", str(STUFE_H))}  # die App braucht nur die feinste Stufe
    for key, g in kacheln.items():
        with open(os.path.join(gen, "resources", "g", "g%s.json" % key), "w") as f:
            json.dump(g, f)
        xml.append('    <jsonData id="g%s" filename="g/g%s.json"/>' % (key, key))
        lv, ty, tx = key.split("_")
        faelle.setdefault(int(lv) * 100 + int(ty), []).append((int(tx), key))
    with open(os.path.join(gen, "resources", "gelaende.xml"), "w") as f:
        f.write("<resources>\n" + "\n".join(xml) + "\n</resources>\n")
    # Eine Funktion je Kachelzeile: kleine Funktionen, kein großes Verzeichnis im Speicher
    m = ["import Toybox.Lang;", "", "// Erzeugt von tools/eigen_gelaende.py paket, nicht von Hand ändern.", "// " + k["quelle"],
         "module FeinDaten {", "    const LAT0 = %sd;" % k["lat0"], "    const LON0 = %sd;" % k["lon0"],
         "    const KX = %sd;" % k["kx"], "    const KY = %sd;" % k["ky"],
         "    const NX = %d; // km" % k["nx"], "    const NY = %d;" % k["ny"], "",
         "    function id(stufe as Number, ty as Number, tx as Number) as ResourceId? {", "        switch (stufe * 100 + ty) {"]
    m += ["            case %d: return z%d(tx);" % (z, z) for z in sorted(faelle)]
    m += ["        }", "        return null;", "    }"]
    for z in sorted(faelle):
        m += ["", "    function z%d(tx as Number) as ResourceId? {" % z, "        switch (tx) {"]
        m += ["            case %d: return Rez.JsonData.g%s;" % f for f in sorted(faelle[z])]
        m += ["        }", "        return null;", "    }"]
    with open(os.path.join(gen, "FeinDaten.mc"), "w") as f:
        f.write("\n".join(m + ["}", ""]))
    print(len(kacheln), "Kacheln ->", os.path.normpath(gen))


if __name__ == "__main__":
    if sys.argv[1:2] == ["rechne"]:
        rechne(sys.argv[2])
    elif sys.argv[1:] == ["paket"]:
        paket()
    else:
        sys.exit(__doc__)
