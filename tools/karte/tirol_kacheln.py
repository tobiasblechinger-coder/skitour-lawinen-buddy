"""Datenkacheln für die App: je 1 x 1 km eine Textdatei mit Neigung (10 m) und Exposition (20 m).
Aufruf im Arbeitsordner mit z_*.npz (tirol_gelaende.py): tirol_kacheln.py <zielordner>

Raster wie in tirol_gelaende.py (Feld = DLA x DLO Grad ab LA, LO). Datei <zeile>/<spalte>.txt = 100 x 100 Felder, als 50 x 50 Blöcke zu
2 x 2 Feldern, von Süden nach Norden, je Zeile von Westen nach Osten. Block = 4 Zeichen (35..125 ohne 92, Basis 90, kleinste Stelle zuerst):
exposition + 8 * (sw + 53 * (so + 53 * (nw + 53 * no))), Exposition 0..7 = N, NO, ..; Neigung 0..44 Grad, darüber STEIL, 52 = keine Daten."""
import glob, os, sys
import numpy as np
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__))]
import tirol_gelaende as tg

STEIL = [45, 47, 49, 52, 55, 59, 64]     # Codes 45..51: angezeigter Wert, je die nächstliegende Stufe
GRENZ = [47, 48, 50.5, 53.5, 57, 61.5]   # ab hier gilt der jeweils nächste Wert
Z = np.array([c for c in range(35, 126) if c != 92], "u1")
N = 100


def code(s):
    """Neigung (Grad) -> 0..51, 52 ohne Daten. Gerundet wie in eigen_gelaende.py."""
    k = np.rint(np.nan_to_num(s)).astype("i4")
    return np.where(np.isnan(s), 52, np.where(k < 45, k, 45 + np.digitize(np.nan_to_num(s), GRENZ)))


def mosaik():
    T = [(int(d["c0"]), int(d["r0"]), d["z"]) for d in map(np.load, sorted(glob.glob("z_*.npz")))]
    c0, r0 = min(t[0] for t in T) // N * N, min(t[1] for t in T) // N * N
    c1, r1 = -(-max(t[0] + t[2].shape[1] for t in T) // N) * N, -(-max(t[1] + t[2].shape[0] for t in T) // N) * N
    z = np.full((r1 - r0, c1 - c0), np.nan, "f4")
    for c, r, a in T:
        a = np.where(a < -9000, np.nan, a / 10).astype("f4")
        q = z[r - r0:r - r0 + a.shape[0], c - c0:c - c0 + a.shape[1]]
        q[...] = np.where(np.isnan(q), a, q)
    return z, c0, r0


def streifen(z, r0, j):
    """100 Feldzeilen ab Zeile j: (Codes, Exposition je 2 x 2)."""
    a = np.full((N + 2, z.shape[1] + 2), np.nan, "f4")
    u, o = max(0, j - 1), min(z.shape[0], j + N + 1)
    a[u - j + 1:o - j + 1, 1:-1] = z[u:o]
    ky, kx = tg.metre(tg.LA + (r0 + j + np.arange(N) + .5) * tg.DLA)
    gx = ((a[:-2, 2:] + 2 * a[1:-1, 2:] + a[2:, 2:]) - (a[:-2, :-2] + 2 * a[1:-1, :-2] + a[2:, :-2])) / (8 * tg.DLO * kx)[:, None]
    gy = ((a[2:, :-2] + 2 * a[2:, 1:-1] + a[2:, 2:]) - (a[:-2, :-2] + 2 * a[:-2, 1:-1] + a[:-2, 2:])) / (8 * tg.DLA * ky)[:, None]
    c = code(np.where(np.isnan(a[1:-1, 1:-1]), np.nan, np.degrees(np.arctan(np.hypot(gx, gy)))))
    b = lambda g: np.nan_to_num(g).reshape(N // 2, 2, -1, 2).sum(axis=(1, 3))
    az = np.degrees(np.arctan2(-b(gx), -b(gy))) % 360
    return c, ((az + 22.5) // 45).astype("i4") % 8


def text(c, e):
    v = e + 8 * (c[::2, ::2] + 53 * (c[::2, 1::2] + 53 * (c[1::2, ::2] + 53 * c[1::2, 1::2])))
    return Z[np.stack([v // 90**k % 90 for k in range(4)], -1)].tobytes()


if __name__ == "__main__":
    ziel = sys.argv[1]
    z, c0, r0 = mosaik()
    n = 0
    for j in range(0, z.shape[0], N):
        c, e = streifen(z, r0, j)
        for i in range(0, z.shape[1], N):
            q = c[:, i:i + N]
            if (q == 52).all():
                continue
            d = os.path.join(ziel, str((r0 + j) // N))
            os.makedirs(d, exist_ok=True)
            open(os.path.join(d, "%d.txt" % ((c0 + i) // N)), "wb").write(text(q, e[:, i // 2:(i + N) // 2]))
            n += 1
    print(n, "Kacheln", z.shape)
