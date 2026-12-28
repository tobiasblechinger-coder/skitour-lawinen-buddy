#!/bin/bash
# tirol_bauen.sh fr965|fenix [kacheln...]: baut aus osm_*.osm im Arbeitsordner aus_<name>/gmapsupp.img
set -e
H=$(cd "$(dirname "$0")" && pwd); N=$1; shift
case $N in fr965) ST=stil; TY=typ.txt; ID=7432; NAME="Hangneigung Tirol";; fenix) ST=stil_fenix; TY=typ_fenix.txt; ID=7433; NAME="Hangneigung Tirol F";; esac
rm -rf aus_$N; mkdir aus_$N; sed "s/^FID=.*/FID=$ID/" "$H/$TY" > aus_$N/typ.txt
K="$*"; [ -n "$K" ] || K=$(ls osm_*.osm | sort -V | sed 's/osm_\(.*\)\.osm/\1/')
i=0; for k in $K; do i=$((i+1)); printf 'mapname: %d%04d\ndescription: %s %s\ninput-file: %s/osm_%s.osm\n' $ID $i "$NAME" $k "$PWD" $k; done > aus_$N/kacheln.txt
unset JAVA_TOOL_OPTIONS _JAVA_OPTIONS
java -Xmx9g -jar /usr/share/mkgmap/mkgmap.jar --output-dir=aus_$N --max-jobs=4 --style-file="$H/$ST" --family-id=$ID --product-id=1 --family-name="$NAME" --series-name="$NAME" \
 --area-name="Tirol" --description="$NAME" --latin1 --draw-priority=30 --order-by-decreasing-area --min-size-polygon=4 --reduce-point-density-polygon=1 \
 --copyright-message="BEV CC BY 4.0, OpenStreetMap ODbL, Overture" --gmapsupp -c aus_$N/kacheln.txt aus_$N/typ.txt > aus_$N/log.txt 2>&1 || { tail -5 aus_$N/log.txt; exit 1; }
grep -iE "exception|error|warn|taken|SEVERE" aus_$N/log.txt | head
# Der Kopf nennt mehr Blöcke, als mkgmap schreibt: auf die genannte Größe auffüllen.
python3 - aus_$N/gmapsupp.img <<'PY'
import struct, sys
p = sys.argv[1]; d = open(p, "rb").read()
bl = 1 << (d[0x61] + d[0x62]); soll = struct.unpack_from("<I", d, 0x1ca)[0] * 512
assert 0 <= soll - len(d) <= bl, (soll, len(d), bl)
open(p, "ab").write(bytes(soll - len(d)))
print("Größe", soll, "Block", bl)
PY
