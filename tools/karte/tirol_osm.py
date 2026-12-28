"""Schreibt je Kachel osm_<kachel>.osm für mkgmap. Aufruf im Arbeitsordner: tirol_osm.py [prozesse]"""
import itertools, os, pickle, sys
import numpy as np
import shapely
from shapely import STRtree, box, from_wkb
from shapely.validation import make_valid
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__))]
import tirol_gelaende as tg

STR = {**dict.fromkeys(("motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential"), "strasse"),
       **dict.fromkeys(("track", "service"), "fahrweg"), **dict.fromkeys(("path", "footway", "steps", "cycleway"), "pfad")}


def text(s):
    return s.encode("cp1252", "ignore").decode("cp1252") if s else s


def objekte():
    """(Geometrie, Tags) aller Overture-Objekte in Rastermetern."""
    G, T = [], []
    for typ in ("land", "water", "land_use", "segment", "division"):
        for sub, cl, name, ele, wkb in pickle.load(open(typ + ".pkl", "rb")):
            g, name = from_wkb(wkb), text(name)
            art = g.geom_type
            if typ == "land":
                t = {"punkt": "gipfel", "name": name, "ele": ele} if cl == "peak" else {"hang": "wald"}
                if cl == "peak":
                    if not name:
                        continue
                    g = g.representative_point()
                elif "Polygon" not in art:
                    continue
            elif typ == "water":
                if "Polygon" in art:
                    t = {"flaeche": "wasser"}
                elif "Line" in art and cl in ("stream", "river"):
                    t = {"weg": "bach"}
                else:
                    continue
            elif typ == "land_use":
                if cl == "residential" and "Polygon" in art:
                    t = {"flaeche": "ort"}
                elif cl in ("sled", "skitour") and "Line" in art:
                    t = {"weg": {"sled": "rodel", "skitour": "skitour"}[cl], "name": name}
                else:
                    continue
            elif typ == "segment":
                t = {"weg": STR[cl], "name": name}
            else:
                if not name:
                    continue
                g, t = g.representative_point(), {"punkt": {"hamlet": "weiler", "city": "stadt", "town": "stadt"}.get(cl, "ort"), "name": name}
            G.append(g)
            T.append(t)
    f = lambda c: np.column_stack(tg.xy(c[:, 1], c[:, 0]))
    return shapely.transform(np.array(G, dtype=object), f), T


def esc(s):
    return "".join(c for c in str(s) if c >= " ").replace("&", "&amp;").replace('"', "&quot;").replace("<", "&lt;")


def schreibe(k):
    s, w, n, e = tg.grenzen(k)
    x0, y0 = tg.xy(s, w)
    A = box(x0, y0, *tg.xy(n, e))
    ids, nodes, NO, WO, RO = itertools.count(1), {}, [], [], []
    tags = lambda t: "".join('<tag k="%s" v="%s"/>' % (a, esc(b)) for a, b in t.items() if b not in (None, ""))
    ll = lambda x, y: (tg.LO + x / 10 * tg.DLO, tg.LA + y / 10 * tg.DLA)

    def node(x, y):
        a = tuple(round(v, 7) for v in ll(x, y))
        if a not in nodes:
            nodes[a] = next(ids)
            NO.append('<node id="%d" version="1" lat="%.7f" lon="%.7f"/>' % (nodes[a], a[1], a[0]))
        return nodes[a]

    def way(co, t):
        i = next(ids)
        WO.append('<way id="%d" version="1">%s%s</way>' % (i, "".join('<nd ref="%d"/>' % node(*c[:2]) for c in co), tags(t)))
        return i

    def flaeche(p, t, m=1500):
        if p.is_empty:
            return
        if p.geom_type != "Polygon":
            for q in getattr(p, "geoms", []):
                flaeche(q, t, m)
            return
        a = p.bounds
        if a[2] - a[0] > m or a[3] - a[1] > m:
            for i in range(int((a[0] - x0) // 1500), int((a[2] - x0) // 1500) + 1):
                for j in range(int((a[1] - y0) // 1500), int((a[3] - y0) // 1500) + 1):
                    flaeche(p.intersection(box(x0 + i * 1500, y0 + j * 1500, x0 + i * 1500 + 1500, y0 + j * 1500 + 1500)), t, 1501)
            return
        if p.area < 30:
            return
        if not p.interiors:
            way(p.exterior.coords, t)
            return
        o, inn = way(p.exterior.coords, {}), [way(r.coords, {}) for r in p.interiors]
        RO.append('<relation id="%d" version="1"><member type="way" ref="%d" role="outer"/>%s%s</relation>' % (
            next(ids), o, "".join('<member type="way" ref="%d" role="inner"/>' % i for i in inn), tags({"type": "multipolygon", **t})))

    def linie(p, t):
        if p.geom_type == "LineString":
            if p.length > 5:
                way(p.coords, t)
        else:
            for q in getattr(p, "geoms", []):
                linie(q, t)

    H, L, LK = pickle.load(open("g_%s.pkl" % k, "rb"))
    for t, P in H.items():
        for p in P:
            flaeche(p, {"hang": t})
    for h, X in L.items():
        for l in X:
            linie(l, {"hoehe": 100 if h % 100 == 0 else 20, "ele": h})
    for p in LK:
        flaeche(p, {"flaeche": "leer"})
    way(A.exterior.coords, {"grund": "ja"})
    for i in sorted(BAUM.query(A, predicate="intersects")):
        g, t = GEO[i], TAG[i]
        if "punkt" in t:
            lo, la = ll(g.x, g.y)
            NO.append('<node id="%d" version="1" lat="%.7f" lon="%.7f">%s</node>' % (next(ids), la, lo, tags(t)))
            continue
        g = (g if g.is_valid else make_valid(g)).simplify(4 if t.get("hang") else 3 if t.get("weg") == "bach" else 2 if "weg" in t else 0).intersection(A)
        (linie if "weg" in t else flaeche)(g, t)
    with open("osm_%s.osm" % k, "w", encoding="utf-8") as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<osm version="0.6" generator="x">\n<bounds minlat="%.9f" minlon="%.9f" maxlat="%.9f" maxlon="%.9f"/>\n' % (s, w, n, e))
        f.write("\n".join(NO + WO + RO) + "\n</osm>\n")
    return "%s: %d Punkte, %d Wege, %d Relationen" % (k, len(NO), len(WO), len(RO))


if __name__ == "__main__":
    from multiprocessing import get_context
    GEO, TAG = objekte()
    BAUM = STRtree(GEO)
    print(len(TAG), "Objekte", flush=True)
    K = sys.argv[2:] or tg.liste()
    with get_context("fork").Pool(int(sys.argv[1]) if len(sys.argv) > 1 else 2) as p:   # je Prozess bis 4 GB
        for t in p.imap_unordered(schreibe, K):
            print(t, flush=True)
    print("FERTIG", flush=True)
