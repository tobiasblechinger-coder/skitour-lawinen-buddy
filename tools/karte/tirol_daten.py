"""Lädt Karteninhalte (Overture Maps, u. a. OpenStreetMap) für ganz Tirol: tirol_daten.py <thema/typ> ...; Ergebnis <typ>.pkl."""
import io, pickle, re, sys, threading
from concurrent.futures import ThreadPoolExecutor
import pyarrow as pa, pyarrow.parquet as pq, requests

B, V = "https://overturemaps-us-west-2.s3.amazonaws.com/", "release/2026-12-16.0/"
W, S, E, N = 10.05, 46.60, 13.05, 47.80
STRASSE = ("motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential", "track", "service", "path", "footway", "steps", "cycleway")
WILL = {"land": lambda r: r["subtype"] == "forest" or r["class"] in ("wood", "peak"), "water": lambda r: True,
        "land_use": lambda r: r["class"] in ("residential", "sled", "skitour"), "segment": lambda r: r["class"] in STRASSE,
        "division": lambda r: r["class"] in ("city", "town", "village", "hamlet"),
        "division_area": lambda r: r["region"] == "AT-7" and r["subtype"] == "region"}
FELDER = ("geometry", "bbox", "subtype", "class", "names", "elevation", "region")
loc = threading.local()


def get(u, a, b):
    if not hasattr(loc, "s"):
        loc.s = requests.Session()
    for k in range(5):
        try:
            r = loc.s.get(u, headers={"Range": "bytes=%d-%d" % (a, b)}, timeout=60)
            r.raise_for_status()
            if len(r.content) != b - a + 1:
                raise IOError("unvollständig")
            return r.content
        except Exception:
            if k == 4:
                raise


class F(io.RawIOBase):
    def __init__(s, k, n):
        s.u, s.n, s.p = B + k, n, 0
        s.end = get(s.u, max(0, n - 2_000_000), n - 1)
        s.a = n - len(s.end)
    def seekable(s): return True
    def readable(s): return True
    def seek(s, o, w=0):
        s.p = o if w == 0 else s.p + o if w == 1 else s.n + o
        return s.p
    def tell(s): return s.p
    def read(s, n=-1):
        n = s.n - s.p if n < 0 else n
        a = s.p
        s.p = min(s.n, a + n)
        if n == 0:
            return b""
        return s.end[a - s.a:a - s.a + n] if a >= s.a else get(s.u, a, min(s.n, a + n) - 1)


def datei(kn, typ):
    f = pq.ParquetFile(F(*kn), pre_buffer=True)
    m = f.metadata
    c = {m.schema.column(i).path: i for i in range(m.num_columns)}
    out = []
    for g in range(m.num_row_groups):
        s = lambda p: m.row_group(g).column(c["bbox." + p]).statistics
        if s("xmin").min <= E and s("xmax").max >= W and s("ymin").min <= N and s("ymax").max >= S:
            t = f.read_row_group(g, columns=[x for x in FELDER if x in f.schema_arrow.names])
            b = t["bbox"].combine_chunks()
            q = lambda p: b.field(p).to_numpy()
            t = t.filter(pa.array((q("xmin") <= E) & (q("xmax") >= W) & (q("ymin") <= N) & (q("ymax") >= S))).drop(["bbox"])
            for x in t.to_batches(max_chunksize=20000):
                for r in x.to_pylist():
                    if WILL[typ](r):
                        out.append((r.get("subtype"), r.get("class"), (r.get("names") or {}).get("primary"), r.get("elevation"), r["geometry"]))
    return out


for t in sys.argv[1:]:
    typ = t.split("=")[-1]
    x = requests.get(B, params={"list-type": 2, "prefix": V + t + "/"}, timeout=30).text
    L = [(k, int(n)) for k, n in re.findall(r"<Key>([^<]+)</Key>.*?<Size>(\d+)</Size>", x)]
    with ThreadPoolExecutor(8) as p:
        R = [r for d in p.map(lambda k: datei(k, typ), L) for r in d]
    pickle.dump(R, open(typ + ".pkl", "wb"))
    print(typ, len(L), "Dateien", len(R), "Objekte", flush=True)
