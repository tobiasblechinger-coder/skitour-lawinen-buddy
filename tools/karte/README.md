# Garmin-Karte mit Hangneigung (Entwurf, Gebiet Leutasch)

Reihenfolge, alles in einem eigenen Arbeitsordner aufrufen:

1. `ov.py theme=base/type=land_use theme=base/type=land theme=base/type=water theme=transportation/type=segment` lädt Wege, Wald, Gewässer, Gipfel und Skitouren (Overture Maps).
2. `flaechen.py <raster.npz>` macht aus dem 10-m-Höhenraster (Feld `laser`, Zeile 0 = Süden, siehe `../eigen_gelaende.py`) Neigungsflächen, Höhenlinien und Bereiche ohne Daten.
3. `osm.py` schreibt `karte.osm`.
4. `bauen.sh` baut mit mkgmap `aus/gmapsupp.img`.

5. Prüfen (Ordner `end` vorher anlegen): `pruefe_aufbau.py aus/gmapsupp.img end/s_`, `pruefe_objekte.py end/s_`, `pruefe_inhalt.py end/s_ <raster.npz>`. Liest jedes Objekt mit eigenem Leser und vergleicht die Neigungsflächen mit dem Laserraster.

Bereiche ohne Höhendaten und die weiteste Zoomstufe (ohne Neigungsflächen) sind schraffiert, damit sie nicht wie flaches Gelände aussehen.
Weit herausgezoomt vereinfacht mkgmap die Flächen: kleine Steilstellen können dort fehlen.

Quellen: Gelände BEV (CC BY 4.0); Karte © OpenStreetMap-Mitwirkende (ODbL), bezogen über Overture Maps.

## Ganz Tirol

`tirol_daten.py` (Themen wie oben, dazu `theme=divisions/type=division` und `theme=divisions/type=division_area`), `tirol_gelaende.py alle`, `tirol_osm.py`, `tirol_bauen.sh fr965|fenix`, `tirol_pruefen.py aus_fr965|aus_fenix`.
89 Kacheln auf einem gemeinsamen Raster. `fenix` nutzt nur Farben der 64er-Palette und dünnere Linien (`typ_fenix.py`).
