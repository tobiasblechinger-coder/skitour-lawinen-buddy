"""Prüft gmapsupp.img ohne mkgmap: Aufbau, jedes Objekt jeder Kachel, Neigungsflächen gegen das Laserraster.
Aufruf im Arbeitsordner: tirol_pruefen.py <ordner mit gmapsupp.img und kacheln.txt> [prozesse]"""
import collections, os, re, struct, sys
import numpy as np
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__))]
import tirol_gelaende as tg

u16 = lambda b, o: struct.unpack_from("<H", b, o)[0]
u32 = lambda b, o: struct.unpack_from("<I", b, o)[0]
s16 = lambda b, o: struct.unpack_from("<h", b, o)[0]
u24 = lambda b, o: b[o] | b[o + 1] << 8 | b[o + 2] << 16
s24 = lambda b, o: (lambda v: v - (1 << 24) if v >> 23 else v)(u24(b, o))
ORD = [0x4b, 0x10f01, 0x10f07, 0x10f06, 0x10f02, 0x10f03, 0x10f04, 0x10f05, 0x10f08]


def aufbau(d):
    assert d[0x10:0x16] == b"DSKIMG" and d[0x1fe:0x200] == b"\x55\xaa" and d[0] == 0
    bs = 1 << (d[0x61] + d[0x62])
    assert u16(d, 0x63) * bs == len(d) == u32(d, 0x1ca) * 512, ("Größe", u16(d, 0x63) * bs, len(d), u32(d, 0x1ca) * 512)
    F, p, ende = {}, d[0x40] * 512, None
    while ende is None or p < ende:
        if d[p] == 1:
            n = d[p + 1:p + 9].decode().strip() + "." + d[p + 9:p + 12].decode().strip()
            f = F.setdefault(n, [u32(d, p + 12), [], 0])
            assert u16(d, p + 16) >> 8 == f[2], ("Teilnummer", n)
            f[2] += 1
            f[1] += [b for b in struct.unpack_from("<240H", d, p + 32) if b != 0xffff]
            if n == ".":
                ende = f[0] if f[0] else len(f[1]) * bs
        p += 512
    used = set()
    for n, (s, b, _) in F.items():
        assert b == list(range(b[0], b[0] + len(b))), ("Lücke", n)
        assert not used & set(b), ("Überlappung", n)
        used |= set(b)
        assert n == "." or len(b) == -(-s // bs), ("Blockzahl", n)
        assert (max(b) + 1) * bs <= len(d)
    return bs, {n: d[b[0] * bs:b[0] * bs + s] for n, (s, b, _) in F.items() if n != "."}


def linie(b, ext, x, y, sh):
    v, n, p = int.from_bytes(b[1:], "little"), (len(b) - 1) * 8, 0
    W = lambda k: 2 + (k if k <= 9 else 2 * k - 9)
    xb, yb = W(b[0] & 15), W(b[0] >> 4)

    def g(k):
        nonlocal p
        r = v >> p & (1 << k) - 1
        p += k
        return r
    sx = g(1); nx = g(1) if sx else 0
    sy = g(1); ny = g(1) if sy else 0
    if ext:
        g(1)
    xb += not sx; yb += not sy

    def d(w, same, neg):
        if same:
            q = g(w)
            return -q if neg else q
        t, h = 0, 1 << (w - 1)
        while 1:
            q = g(w)
            if q == h:
                t += h - 1
                continue
            return q + t if q < h else (q - 2 * h) - t
    pts = [(x, y)]
    leer = 0
    while n - p >= xb + yb:
        dx, dy = d(xb, sx, nx), d(yb, sy, ny)
        if dx == 0 == dy:
            if n - p < 8:
                break
            leer += 1
        x += dx << sh; y += dy << sh
        pts.append((x, y))
    assert p <= n
    return pts, leer


def objekte(T, R, L):
    for n, b in (("TRE", T), ("RGN", R), ("LBL", L)):
        assert b[2:12] == b"GARMIN " + n.encode() and b[13] == 0
    N, E, S, W = [s24(T, 0x15 + 3 * i) for i in range(4)]
    lo, ls, so, ss = [u32(T, 0x21 + 4 * i) for i in range(4)]
    lev = [(T[lo + 4 * i] & 15, T[lo + 4 * i + 1], u16(T, lo + 4 * i + 2)) for i in range(ls // 4)]
    eo, es, er = u32(T, 0x7c), u32(T, 0x80), u16(T, 0x84)
    sub, o = [], so
    for k, (nr, bits, n) in enumerate(lev):
        for i in range(n):
            s = dict(rgn=u24(T, o), fl=T[o + 3], lon=s24(T, o + 4), lat=s24(T, o + 7), w=u16(T, o + 10) & 0x7fff, h=u16(T, o + 12), lev=nr, bits=bits)
            o += 14
            if k < len(lev) - 1:
                s["next"] = u16(T, o); o += 2
            sub.append(s)
    assert o + 4 - so == ss
    for s in sub:
        assert "next" not in s or 1 <= s["next"] <= len(sub) and sub[s["next"] - 1]["lev"] < s["lev"]
    rd, rs = u32(R, 0x15), u32(R, 0x19)
    ext = [(u32(T, eo + er * i), u32(T, eo + er * i + 4)) for i in range(es // er)]
    lb, lz, lm = u32(L, 0x15), u32(L, 0x19), L[0x1d]
    po, pz, pm = u32(L, 0x57), u32(L, 0x5b), L[0x5f]

    def label(o, punkt=0):
        if punkt and o & 0x400000:
            a = po + ((o & 0x3fffff) << pm)
            assert a + 3 <= po + pz
            o = u24(L, a)
        o &= 0x3fffff
        if not o:
            return ""
        a = lb + (o << lm)
        assert a < lb + lz
        return L[a:L.index(b"\0", a, lb + lz)].decode("cp1252")
    O, feh = [], collections.Counter()

    def dazu(s, art, t, p, name):
        m = 1 << (24 - s["bits"])
        if any(not (W - 2 * m <= x <= E + 2 * m and S - 2 * m <= y <= N + 2 * m) for x, y in p):
            feh["außerhalb Kachel"] += 1
        if any(abs(x - s["lon"]) > (s["w"] + 2) * m or abs(y - s["lat"]) > (s["h"] + 2) * m for x, y in p):
            feh["außerhalb Teil"] += 1
        if art == "F" and (len(p) < 3 or sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])) == 0):
            feh["leere Fläche"] += 1
        if art == "L" and len(p) < 2:
            feh["leere Linie"] += 1
        O.append((s["lev"], art, t, p, name))
    for k, at in enumerate((0x1d, 0x39)):
        base, ln = u32(R, at), u32(R, at + 4)
        assert base + ln <= len(R)
        for i, s in enumerate(sub):
            o, e, sh = base + ext[i][k], base + (ext[i + 1][k] if i + 1 < len(ext) else ln), 24 - s["bits"]
            assert o <= e <= base + ln
            while o < e:
                fl = R[o + 1]
                t, x, y = 0x10000 | R[o] << 8 | fl & 31, s["lon"] + (s16(R, o + 2) << sh), s["lat"] + (s16(R, o + 4) << sh)
                o += 6
                if R[o] & 1:
                    n = R[o] >> 1; o += 1
                else:
                    n = u16(R, o) >> 2; o += 2
                assert o + n <= e and not fl & 0x80
                p, z = linie(R[o:o + n], 1, x, y, sh)
                feh["doppelter Punkt"] += z
                o += n
                name = ""
                if fl & 0x20:
                    name = label(u24(R, o)); o += 3
                dazu(s, "FL"[k], t, p, name)
            assert o == e
    for i, s in enumerate(sub):
        a = s["rgn"]
        b = sub[i + 1]["rgn"] if i + 1 < len(sub) else rs
        if not s["fl"]:
            assert a == b
            continue
        sh, kinds, o = 24 - s["bits"], [f for f in (16, 32, 64, 128) if s["fl"] & f], rd + a
        off = [o + 2 * (len(kinds) - 1)] + [o + u16(R, o + 2 * j) for j in range(len(kinds) - 1)] + [rd + b]
        for j, f in enumerate(kinds):
            o, e = off[j], off[j + 1]
            assert o <= e
            while o < e:
                t, v = R[o], u24(R, o + 1)
                x, y = s["lon"] + (s16(R, o + 4) << sh), s["lat"] + (s16(R, o + 6) << sh)
                o += 8
                if f < 64:
                    st = 0
                    if v >> 23:
                        st = R[o]; o += 1
                    dazu(s, "P", t << 8 | st, [(x, y)], label(v, 1))
                else:
                    if t & 0x80:
                        n = u16(R, o); o += 2
                    else:
                        n = R[o]; o += 1
                    p, z = linie(R[o:o + n + 1], 0, x, y, sh)
                    feh["doppelter Punkt"] += z
                    o += n + 1
                    dazu(s, "L" if f == 64 else "F", t & (63 if f == 64 else 127), p, label(v))
            assert o == e
    return (S, W, N, E), O, feh


def pruefe(a):
    from PIL import Image, ImageDraw
    nr, k, teile = a
    try:
        g, O, feh = objekte(*teile)
    except Exception as f:
        return k, None, repr(f)
    soll = [round(v / tg.U) for v in tg.grenzen(k)]
    if list(g) != soll:
        feh["Kachelgrenze %s statt %s" % (g, soll)] += 1
    d = np.load("z_%s.npz" % k)
    z = np.where(d["z"] < -9000, np.nan, d["z"] / 10)
    c0, r0 = int(d["c0"]), int(d["r0"])
    s = tg.horn(z, r0)
    loch, innen = np.isnan(z), ~np.isnan(s)
    H, B = z.shape
    st = np.digitize(np.nan_to_num(s), [30, 35, 40, 45])
    i = np.s_[3:-3, 3:-3]
    erg = {}
    for lv in (0, 2, 4):
        im = Image.new("L", (B * 2, H * 2), 0)
        dr = ImageDraw.Draw(im)
        for r, t in enumerate(ORD):
            for l, art, ty, p, _ in O:
                if l == lv and art == "F" and ty == t:
                    dr.polygon([(((x * tg.U - tg.LO) / tg.DLO - c0) * 2 - .5, ((y * tg.U - tg.LA) / tg.DLA - r0) * 2 - .5) for x, y in p], fill=r + 1)
        m = np.asarray(im)[1::2, 1::2]
        ist = np.where((m >= 5) & (m <= 8), m - 4, 0)
        ab, n = np.abs(ist - st)[i], innen[i]
        erg[lv] = np.array([(m[i] == 0).sum(), n.sum(), (ab[n] <= 1).sum(), ((st >= 2) & innen)[i].sum(), ((st >= 2) & innen & (ist == 0) & (m != 9))[i].sum(),
                            loch[i].sum(), (loch & (m == 9))[i].sum(), (~loch & (m == 9))[i].sum(), (loch & (m != 9))[i].sum()])
    zahl = collections.Counter((art, t) for l, art, t, p, _ in O if l == 0)
    namen = {n for l, art, t, p, n in O if art == "L" and t == 0x10e07 and n}
    lang = sum(np.hypot(*(np.diff([((x * tg.U) * 75500, (y * tg.U) * 111180) for x, y in p], axis=0).T)).sum() for l, art, t, p, _ in O if l == 0 and art == "L" and t == 0x10e07) / 1000
    return k, (len(O), feh, erg, zahl, namen, lang, sorted({(art, t) for _, art, t, _, _ in O}), max(len(o[3]) for o in O)), None


if __name__ == "__main__":
    from multiprocessing import Pool
    v = sys.argv[1]
    d = open(v + "/gmapsupp.img", "rb").read()
    bs, F = aufbau(d)
    ids = re.findall(r"mapname: (\d+)\n.*\ninput-file: .*osm_(.*)\.osm", open(v + "/kacheln.txt").read())
    print("Datei %d Bytes, Block %d, %d Teile lückenlos und ohne Überlappung, %d Kacheln" % (len(d), bs, len(F), len(ids)))
    assert {n[:8] for n in F if n.endswith(".TRE")} == {a for a, _ in ids}
    print("Sonstige Teile", {n: len(b) for n, b in F.items() if n[-3:] not in ("TRE", "RGN", "LBL")}, "größter Teil", max((len(b), n) for n, b in F.items()))
    A = [(a, k, [F[a + "." + x] for x in ("TRE", "RGN", "LBL")]) for a, k in ids]
    n, feh, summe, zahl, namen, lang, arten, kaputt, mx = 0, collections.Counter(), {}, collections.Counter(), set(), 0, set(), [], 0
    with Pool(int(sys.argv[2]) if len(sys.argv) > 2 else 4) as p:
        for k, r, f in p.imap_unordered(pruefe, A):
            if f:
                kaputt.append((k, f))
                continue
            n += r[0]; feh += r[1]; zahl += r[3]; namen |= r[4]; lang += r[5]; arten |= set(r[6]); mx = max(mx, r[7])
            for lv, x in r[2].items():
                summe[lv] = summe.get(lv, 0) + x
                if lv == 0 and (x[4] > .02 * max(x[3], 5000) or x[8] > .01 * max(x[5], 5000)):
                    print("  auffällig:", k, x.tolist())
    print("Objekte", n, "größtes mit", mx, "Punkten; FEHLER", dict(feh), "unlesbar", kaputt)
    for lv, x in sorted(summe.items()):
        print("Stufe %d: unbemalt %d, Daten %.0f km², höchstens 1 Farbstufe daneben %.2f %%, ab 35° ohne Farbe %.2f %%, Lücken schraffiert %.2f %%, Schraffur auf Daten %.2f km²" % (
            lv, x[0], x[1] / 1e4, x[2] / x[1] * 100, x[4] / x[3] * 100, x[6] / max(x[5], 1) * 100, x[7] / 1e4))
    print("Skitouren %d Stücke, %.0f km, benannt %d: %s" % (zahl["L", 0x10e07], lang, len(namen), "; ".join(sorted(namen)[:40])))
    print("Gipfel", zahl["P", 0x6616], "Orte", zahl["P", 0x0a00], zahl["P", 0x0b00])
    Y = next(b for x, b in F.items() if x.endswith(".TYP"))
    for art, o in (("L", 0x3d), ("F", 0x47)):
        a, z, l = u32(Y, o), u16(Y, o + 4), u32(Y, o + 6)
        X = {(lambda v: (0x10000 | (v >> 5 & 255) << 8 | v & 31) if v & 0x2000 or v >> 13 else v >> 5)(u16(Y, a + z * i)) for i in range(l // z)}
        print("Stil", art, len(X), "ohne Stil:", [hex(t) for b, t in arten if b == art and t not in X], "FID", u16(Y, 0x2f))
