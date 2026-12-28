"""Neigungsflächen, Höhenlinien und Lücken je Kachel aus dem BEV-Laserraster (CC BY 4.0).
Aufruf im Arbeitsordner mit division_area.pkl: tirol_gelaende.py liste | <kachel> ... | alle [prozesse]
Alle Kacheln liegen auf demselben 10-m-Raster (Koordinaten in Rasterfeldern x 10), damit die Ränder zusammenpassen."""
import math, os, pickle, sys, time
import numpy as np

U = 360 / 2**24                       # Garmin-Karteneinheit
AL, AO, HB, HL = 1060, 233, 3, 5      # Kachelgitter in 2048er-Schritten: Ursprung und Größe
DLA, DLO, LA, LO = 10 / 111180, 10 / 75500, 46.0, 9.5
PAD, STAND = 40, "20250915"
BEV = "https://data.bev.gv.at/download/ALS/DTM/" + STAND + "/ALS_DTM_CRS3035RES50000mN%dE%d.tif"


def grenzen(k):
    i, j = map(int, k.split("_"))
    return (AL + i * HB) * 2048 * U, (AO + j * HL) * 2048 * U, (AL + i * HB + HB) * 2048 * U, (AO + j * HL + HL) * 2048 * U


def xy(lat, lon):
    return (lon - LO) / DLO * 10, (lat - LA) / DLA * 10


def metre(lat):
    p = np.radians(lat)
    return 111132.95 - 559.85 * np.cos(2 * p) + 1.175 * np.cos(4 * p), 111412.84 * np.cos(p) - 93.5 * np.cos(3 * p)


def liste():
    from shapely import from_wkb, box
    t = from_wkb(pickle.load(open("division_area.pkl", "rb"))[0][4]).buffer(0.012)
    b, out = t.bounds, []
    for i in range(-5, 40):
        for j in range(-5, 40):
            s, w, n, e = grenzen("%d_%d" % (i, j))
            if e > b[0] and w < b[2] and n > b[1] and s < b[3] and t.intersects(box(w, s, e, n)):
                out.append("%d_%d" % (i, j))
    return out


def hoehen(k):
    """10-m-Höhen (Zeile 0 = Süden, NaN ohne Laser) mit Rand, dazu Feldursprung (c0, r0)."""
    import rasterio
    from rasterio.transform import Affine
    from rasterio.warp import Resampling, reproject, transform_bounds
    from rasterio.windows import Window, from_bounds
    s, w, n, e = grenzen(k)
    c0, r0 = math.floor((w - LO) / DLO) - PAD, math.floor((s - LA) / DLA) - PAD
    c1, r1 = math.ceil((e - LO) / DLO) + PAD, math.ceil((n - LA) / DLA) + PAD
    B, H = c1 - c0, r1 - r0
    ziel = Affine(DLO, 0, LO + c0 * DLO, 0, -DLA, LA + r1 * DLA)
    b = transform_bounds(4326, 3035, LO + c0 * DLO, LA + r0 * DLA, LO + c1 * DLO, LA + r1 * DLA, densify_pts=50)
    summe, anteil = np.zeros((H, B), "f4"), np.zeros((H, B), "f4")
    for ke in range(int(b[0] // 50000) * 50000, int(b[2]) + 1, 50000):
        for kn in range(int(b[1] // 50000) * 50000, int(b[3]) + 1, 50000):
            for versuch in range(5):
                try:
                    with rasterio.open(BEV % (kn, ke), overview_level=0) as src:
                        q = [max(b[0], ke) - 20, max(b[1], kn) - 20, min(b[2], ke + 50000) + 20, min(b[3], kn + 50000) + 20]
                        win = from_bounds(*q, src.transform).round_offsets().round_lengths().intersection(Window(0, 0, src.width, src.height))
                        z, tr, nd = src.read(1, window=win), src.window_transform(win), src.nodata
                    break
                except rasterio.errors.RasterioIOError as f:
                    if "404" in str(f) or "not exist" in str(f):
                        z = None          # außerhalb Österreichs gibt es keine Datei
                        break
                    if versuch == 4:
                        raise
                    time.sleep(3)
                except rasterio.errors.WindowError:
                    z = None
                    break
            if z is None or not z.size:
                continue
            ok = (z != nd) & np.isfinite(z) & (z > -100)
            z = np.where(ok, z, 0).astype("f4")
            teile = []
            for quelle in (z, ok.astype("f4"), np.ones_like(z)):
                t = np.zeros((H, B), "f4")
                reproject(quelle, t, src_transform=tr, src_crs=3035, dst_transform=ziel, dst_crs=4326, resampling=Resampling.average, init_dest_nodata=False)
                teile.append(t)
            neu = (teile[2] > 0) & (anteil == 0)
            summe[neu], anteil[neu] = teile[0][neu], teile[1][neu]
    return np.where(anteil > 0.98, summe / np.maximum(anteil, 1e-6), np.nan)[::-1], c0, r0


def horn(z, r0):
    s = np.full(z.shape, np.nan, "f4")
    ky, kx = metre(LA + (r0 + np.arange(1, z.shape[0] - 1) + .5) * DLA)
    gx = ((z[:-2, 2:] + 2 * z[1:-1, 2:] + z[2:, 2:]) - (z[:-2, :-2] + 2 * z[1:-1, :-2] + z[2:, :-2])) / (8 * DLO * kx)[:, None]
    gy = ((z[2:, :-2] + 2 * z[2:, 1:-1] + z[2:, 2:]) - (z[:-2, :-2] + 2 * z[:-2, 1:-1] + z[:-2, 2:])) / (8 * DLA * ky)[:, None]
    s[1:-1, 1:-1] = np.where(np.isnan(z[1:-1, 1:-1]), np.nan, np.degrees(np.arctan(np.hypot(gx, gy))))
    return s


def kachel(k):
    import contourpy
    from scipy import ndimage as nd
    from shapely import LineString, Polygon, box, simplify
    from shapely.validation import make_valid
    f = "g_%s.pkl" % k
    if os.path.exists(f):
        return "%s schon da" % k
    t0 = time.time()
    z, c0, r0 = hoehen(k)
    t1 = time.time()
    s, w, n, e = grenzen(k)
    rahmen = box(*xy(s, w), *xy(n, e))
    loch = np.isnan(z)
    out, L, LK = {}, {}, []

    def flaechen(gen, a, b, minloch, tol, minfl):
        P = []
        for pts, off in zip(*gen.filled(a, b)):
            r = [pts[u:v] for u, v in zip(off[:-1], off[1:])]
            p = Polygon(r[0], [q for q in r[1:] if abs(Polygon(q).area) > minloch])
            if p.area < minfl:
                continue
            p = simplify(p, tol, preserve_topology=True)
            P.append((p if p.is_valid else make_valid(p)).intersection(rahmen))
        return [p for p in P if not p.is_empty]

    achse = lambda a0, m, st: a0 * 10 + (np.arange(m) + .5) * st
    if not loch.all():
        sl = horn(z, r0)
        leer = np.isnan(sl)                    # am Datenrand mit dem nächsten Wert auffüllen, sonst macht die Glättung dort flacher
        if leer.any() and not leer.all():
            a, b = nd.distance_transform_edt(leer, return_distances=False, return_indices=True)
            sl = sl[a, b]
        sl = np.nan_to_num(sl)
        fein = nd.gaussian_filter(nd.zoom(nd.gaussian_filter(sl, .6), 2, order=1, grid_mode=True, mode="nearest"), 1.0)
        gen = contourpy.contour_generator(achse(c0, fein.shape[1], 5), achse(r0, fein.shape[0], 5), fein, fill_type="OuterOffset")
        for t in (30, 35, 40, 45):
            out[t] = flaechen(gen, t, 1e9, 300, 1.8, 200)
        g = np.maximum(nd.gaussian_filter((~loch).astype(float), 1.2), 1e-6)
        zz = nd.gaussian_filter(np.where(loch, 0, z), 1.2) / g
        zz[loch] = np.nan
        c = contourpy.contour_generator(achse(c0, z.shape[1], 10), achse(r0, z.shape[0], 10), np.ma.masked_invalid(zz))
        for h in range(int(np.nanmin(z) // 20) * 20, int(np.nanmax(z)) + 20, 20):
            X = [simplify(LineString(l), 1.5).intersection(rahmen) for l in c.lines(h) if len(l) > 12]
            L[h] = [l for l in X if not l.is_empty]
    if loch.any():
        lg = contourpy.contour_generator(achse(c0, z.shape[1], 10), achse(r0, z.shape[0], 10), loch.astype(float), fill_type="OuterOffset")
        LK = flaechen(lg, 0.5, 9, 0, 5, 400)
    i = slice(PAD, -PAD)
    np.savez_compressed("z_%s.npz" % k, z=(np.nan_to_num(z[i, i], nan=-999) * 10).round().astype("i2" if np.nanmax(np.nan_to_num(z)) < 3276 else "i4"), c0=c0 + PAD, r0=r0 + PAD)
    pickle.dump((out, L, LK), open(f + ".neu", "wb"))
    os.replace(f + ".neu", f)
    return "%s laden %.0f s, rechnen %.0f s, Daten %.0f %%, Flächen %s, Linien %d" % (k, t1 - t0, time.time() - t1, (~loch).mean() * 100, [len(v) for v in out.values()], sum(map(len, L.values())))


if __name__ == "__main__":
    if sys.argv[1] == "liste":
        L = liste()
        print(len(L), " ".join(L))
    elif sys.argv[1] == "alle":
        from multiprocessing import Pool
        with Pool(int(sys.argv[2]) if len(sys.argv) > 2 else 5, maxtasksperchild=3) as p:
            for t in p.imap_unordered(kachel, liste()):
                print(t, flush=True)
        print("FERTIG", flush=True)
    else:
        for k in sys.argv[1:]:
            print(kachel(k), flush=True)
