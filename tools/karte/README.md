# Garmin-Karte mit Hangneigung (Entwurf, Gebiet Leutasch)

Reihenfolge, alles in einem eigenen Arbeitsordner aufrufen:

1. `ov.py theme=base/type=land_use theme=base/type=land theme=base/type=water theme=transportation/type=segment` lädt Wege, Wald, Gewässer, Gipfel und Skitouren (Overture Maps).
2. `flaechen.py <raster.npz>` macht aus dem 10-m-Höhenraster (Feld `laser`, Zeile 0 = Süden, siehe `../eigen_gelaende.py`) Neigungsflächen, Höhenlinien und Bereiche ohne Daten.
3. `osm.py` schreibt `karte.osm`.
4. `bauen.sh` baut mit mkgmap `aus/gmapsupp.img`.

Bereiche ohne Höhendaten sind schraffiert, damit sie nicht wie flaches Gelände aussehen.
Weit herausgezoomt vereinfacht mkgmap die Flächen: kleine Steilstellen können dort fehlen.

Quellen: Gelände BEV (CC BY 4.0); Karte © OpenStreetMap-Mitwirkende (ODbL), bezogen über Overture Maps.
