#!/bin/bash
# Im Arbeitsordner mit karte.osm aufrufen, braucht mkgmap.
H=$(cd "$(dirname "$0")" && pwd)
rm -rf aus; mkdir aus; java -Xmx3g -jar /usr/share/mkgmap/mkgmap.jar --output-dir=aus --style-file="$H/stil" --family-id=7431 --product-id=1 --family-name="Hangneigung Leutasch" --series-name="Hangneigung" --mapname=74310001 --description="Hangneigung Leutasch" --latin1 --draw-priority=30 --order-by-decreasing-area --min-size-polygon=4 --reduce-point-density-polygon=1 --copyright-message="BEV CC BY 4.0, OpenStreetMap ODbL, Overture" --gmapsupp karte.osm "$H/typ.txt" 2>&1 | grep -iE "exception|error|warn|taken"
# Der Kopf nennt einen Block mehr, als mkgmap schreibt: auf die genannte Größe auffüllen.
python3 - <<'PY'
import struct
p = "aus/gmapsupp.img"; d = open(p, "rb").read()
soll = struct.unpack_from("<I", d, 0x1ca)[0] * 512
assert 0 <= soll - len(d) <= 1024, (soll, len(d))
open(p, "ab").write(bytes(soll - len(d)))
print("Größe", soll)
PY
