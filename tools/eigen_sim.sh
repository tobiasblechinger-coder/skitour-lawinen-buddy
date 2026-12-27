#!/usr/bin/env bash
# eigen_sim.sh tests|bilder -> prüft die Ausgabe "eigen" im Simulator ohne Bildschirm (Aufruf mit xvfb-run).
# Braucht MONKEYC, SKIMATE_KEY und das SDK im PATH. Ergebnis in sim/.
set -uo pipefail
cd "$(dirname "$0")/.."
dev=fr965; out=sim; mkdir -p "$out/roh"
sim=
simulator_neu() {
    [ -n "$sim" ] && { kill "$sim" 2>/dev/null; wait "$sim" 2>/dev/null; }
    simulator >>"$out/simulator.log" 2>&1 & sim=$!
    sleep 5
}
trap 'kill $sim 2>/dev/null' EXIT

if [ "$1" = tests ]; then
    "$MONKEYC" -f eigen.jungle -d $dev -o "$out/test.prg" -y "$SKIMATE_KEY" -t -w || exit 1
    simulator_neu
    timeout 90 monkeydo "$out/test.prg" $dev -t 2>&1 | tee "$out/tests.log"
    grep -q '^PASSED' "$out/tests.log" # monkeydo meldet Fehlschläge nicht über den Rückgabewert
    exit
fi

# bild <name> <ansicht> <sekunden> [<sed-Ausdruck>] [tipp]; tipp = 12 s vor dem Bild aufs Display tippen. Der Simulator startet je Bild neu, sonst hängt er manchmal
bild() {
    local f="edition/eigen/EigenField.mc source/SkimateField.mc" prg p v
    [ -n "${4:-}" ] && sed -i "$4" $f
    prg=$(BIN="$out/bin-$1" JUNGLE=eigen.jungle tools/build.sh $dev "$2" | tail -1)
    git checkout -q -- $f
    [ -f "$prg" ] || { echo "FEHLT $1: $prg"; return; }
    for v in 1 2; do
        simulator_neu
        timeout "$3" monkeydo "$prg" $dev >"$out/$1.log" 2>&1 & p=$!
        if [ "${5:-}" = tipp ]; then
            sleep $(($3 - 14)); xdotool mousemove 341 486 click 1; sleep 12
        else
            sleep $(($3 - 2))
        fi
        import -window root "$out/roh/$1.png"
        wait $p
        grep -q SCREEN "$out/$1.log" && break
        echo "Versuch $v ohne Ausgabe: $(head -c 200 "$out/$1.log")"
    done
    convert "$out/roh/$1.png" -crop 454x454+114+259 +repage "$out/$1.png" # Lage der Anzeige im Fenster
    echo "== $1"; grep -hE '^(SCREEN|LAYOUT (screen|FAIL)|AREA|TERRAIN|TILE|Error|Details|.*(Exception|Watchdog|Overflow))' "$out/$1.log" | sort | uniq -c
}
start() { echo "s/{ mZoom = z; }/{ mZoom = $1; }/"; } # Startradius fest, Einstellungen bleiben im Simulator hängen
bild ohne-gps 5 25
export POS=1
bild gurgl-200 5 45 "$(start 200)" # ohne Laserdaten: Karte vom Server
ort="s/ll = \[46.87d, 11.03d\];/ll = [47.3515d, 11.0945d];/" # über der Rauthhütte, mit Laserdaten
geht="s/^        look();/        mAhead = true;/;s/^        if (mTrack \&\& info.timerState.*/        Spur.demo((mHere as Array)[0] as Double, (mHere as Array)[1] as Double); if (false/" # im Gehen, mit Spur
bild steht-200 5 30 "$ort;$(start 200)"
bild geht-200 5 30 "$ort;$geht;$(start 200)"
bild geht-100 5 30 "$ort;$geht;$(start 100)"
bild tipp-500 5 45 "$ort;$geht;$(start 200)" tipp
bild geht-1000 5 30 "$ort;$geht;$(start 1000)"
bild quellen 5 30 "$ort;$(start 200);s/const SOURCE_S = 6;/const SOURCE_S = 600;/"
