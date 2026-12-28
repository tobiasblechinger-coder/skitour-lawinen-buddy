"""Schreibt typ_fenix.txt: Farben nur aus der 64er-Palette (00/55/AA/FF), dünnere Linien für 240 x 240."""
P = [("0x4b", "#FFFFFF", 1), ("0x10f01", "#AAFFAA", 2), ("0x10f07", "#AAAAAA", 3), ("0x10f06", "#55AAFF", 3), ("0x10f02", "#FFFF55", 4),
     ("0x10f03", "#FFAA00", 5), ("0x10f04", "#FF0000", 6), ("0x10f05", "#AA0000", 7)]
L = [("0x10e01", "#555555", 1, None), ("0x10e02", "#AAAAAA", 1, None), ("0x10e03", "#555555", 2, None), ("0x10e04", "#555555", 1, None),
     ("0x10e05", "#555555", 1, (4, 4)), ("0x10e06", "#AA00FF", 2, (10, 6)), ("0x10e07", "#0000AA", 3, (11, 5)), ("0x10e08", "#55AAFF", 1, None)]
o = ["[_id]", "ProductCode=1", "FID=7433", "CodePage=1252", "[end]", "", "[_drawOrder]"]
o += ["Type=%s,%d" % (t, n) for t, c, n in P] + ["Type=0x10f08,8", "[end]", ""]
for t, c, n in P:
    o += ["[_polygon]", "Type=" + t, 'Xpm="0 0 1 1"', '"1 c %s"' % c, "[end]", ""]
for t, c, w, d in L:
    if d:
        z = "".join("X" if i % sum(d) < d[0] else "." for i in range(32))
        o += ["[_line]", "Type=" + t, "UseOrientation=Y", 'Xpm="32 %d 2 1"' % w, '"X c %s"' % c, '". c none"'] + ['"%s"' % z] * w + ["[end]", ""]
    else:
        o += ["[_line]", "Type=" + t, "LineWidth=%d" % w, "BorderWidth=0", 'Xpm="0 0 1 0"', '"1 c %s"' % c, "[end]", ""]
o += ["[_polygon]", "Type=0x10f08", 'Xpm="32 32 2 1"', '"X c #555555"', '". c #AAAAAA"']
o += ['"%s"' % "".join("X" if (x + y) % 16 < 3 else "." for x in range(32)) for y in range(32)] + ["[end]", ""]
open("typ_fenix.txt", "w").write("\n".join(o))
