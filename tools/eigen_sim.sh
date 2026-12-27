#!/usr/bin/env bash
# eigen_sim.sh tests|bilder -> prüft die Ausgabe "eigen" im Simulator ohne Bildschirm (Aufruf mit xvfb-run).
# Braucht MONKEYC, SKIMATE_KEY und das SDK im PATH. Ergebnis in sim/.
set -uo pipefail
cd "$(dirname "$0")/.."
dev=fr965; out=sim; mkdir -p "$out/roh"
simulator >"$out/simulator.log" 2>&1 & sim=$!
trap 'kill $sim 2>/dev/null' EXIT
sleep 6

if [ "$1" = tests ]; then
    "$MONKEYC" -f eigen.jungle -d $dev -o "$out/test.prg" -y "$SKIMATE_KEY" -t -w || exit 1
    timeout 90 monkeydo "$out/test.prg" $dev -t 2>&1 | tee "$out/tests.log"
    grep -q '^PASSED' "$out/tests.log" # monkeydo meldet Fehlschläge nicht über den Rückgabewert
    exit
fi

# bild <name> <ansicht> <fall> <sekunden>
bild() {
    local prg; prg=$(BIN="$out/bin-$1" JUNGLE=eigen.jungle tools/build.sh $dev "$2" "$3" | tail -1)
    [ -f "$prg" ] || { echo "FEHLT $1: $prg"; return; }
    timeout "$4" monkeydo "$prg" $dev >"$out/$1.log" 2>&1 & local p=$!
    # Zwei Bilder im Abstand von 3 s: Hinweise auf der Karte wechseln in diesem Takt mit der Stufe.
    sleep $(($4 - 6)); import -window root "$out/roh/$1-a.png"
    sleep 3; import -window root "$out/roh/$1-b.png"
    wait $p
    for x in a b; do # Lage der Anzeige im Fenster des Simulators (fr965, 454 x 454)
        convert "$out/roh/$1-$x.png" -crop 454x454+114+259 +repage "$out/$1-$x.png"
    done
    echo "== $1"; grep -hE '^(SCREEN|LAYOUT (screen|FAIL)|AREA|TERRAIN|Error)' "$out/$1.log" | sort | uniq -c
}
bild zahl 3 0 14
bild hang-voraus 2 0 14
bild hang-oberhalb 2 2 14
POS=1 bild karte 5 0 45
# Dieselbe Karte mit der Warnung, die im Test sonst nie auftritt.
sed -i 's/var mAlertsOff as Boolean = false;/var mAlertsOff as Boolean = true;/' source/SkimateField.mc
POS=1 bild karte-warnung 5 0 45
git checkout -q source/SkimateField.mc
# Zahl direkt unter mir statt steilster Wert.
sed -i 's/mMapHere = v == 1;/mMapHere = true;/' source/SkimateField.mc
POS=1 bild karte-hier 5 0 45
git checkout -q source/SkimateField.mc
