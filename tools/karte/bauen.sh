#!/bin/bash
# Im Arbeitsordner mit karte.osm aufrufen, braucht mkgmap.
H=$(cd "$(dirname "$0")" && pwd)
rm -rf aus; mkdir aus; java -Xmx3g -jar /usr/share/mkgmap/mkgmap.jar --output-dir=aus --style-file="$H/stil" --family-id=7431 --product-id=1 --family-name="Hangneigung Leutasch" --series-name="Hangneigung" --mapname=74310001 --description="Hangneigung Leutasch" --latin1 --draw-priority=30 --order-by-decreasing-area --min-size-polygon=2 --copyright-message="BEV CC BY 4.0, OpenStreetMap ODbL, Overture" --gmapsupp karte.osm "$H/typ.txt" 2>&1 | grep -iE "exception|error|warn|taken"
