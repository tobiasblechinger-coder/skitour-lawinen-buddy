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

# bild <name> <ansicht> <sekunden> [<sed-Ausdruck>]. Der Simulator startet je Bild neu, sonst hängt er manchmal
bild() {
    local f="edition/eigen/EigenField.mc edition/eigen/Kacheln.mc source/SkimateField.mc" prg p v
    [ -n "${4:-}" ] && sed -i "$4" $f
    prg=$(BIN="$out/bin-$1" JUNGLE=eigen.jungle tools/build.sh $dev "$2" | tail -1)
    git checkout -q -- $f
    [ -f "$prg" ] || { echo "FEHLT $1: $prg"; return; }
    for v in 1 2; do
        simulator_neu
        timeout "$3" monkeydo "$prg" $dev >"$out/$1.log" 2>&1 & p=$!
        sleep $(($3 - 2))
        import -window root "$out/roh/$1.png"
        wait $p
        grep -q SCREEN "$out/$1.log" && break
        echo "Versuch $v ohne Ausgabe: $(head -c 200 "$out/$1.log")"
    done
    convert "$out/roh/$1.png" -crop 454x454+114+259 +repage "$out/$1.png" # Lage der Anzeige im Fenster
    echo "== $1"; grep -hE '^(SCREEN|LAYOUT (screen|FAIL)|AREA|TERRAIN|TILE|KACHEL|Error|Details|.*(Exception|Watchdog|Overflow))' "$out/$1.log" | sort | uniq -c
    grep -hE '^  - .* at ' "$out/$1.log" | sed -E 's#/home/[^ ]*/##' | head -12
}
hier() { echo "s/ll = \\[46.87d, 11.03d\\];/ll = [$1d, $2d];/"; }
# fester Testbericht, Stufe 3, 2410 m, mit diesen Problemen (alle Expositionen)
probleme() {
    local p="" t; for t in "$@"; do p="$p{ \"t\" => \"$t\", \"a\" => 255 }, "; done
    echo "s/^        SkimateField.compute(info);/&\n        mAltErr = 0; mAlt = 2410; mAltOk = true; mBulletin = TestCases.bulletin(0); mLevel = 3; (mBulletin as Dictionary)[\"p\"] = [${p%, }];/"
}
bericht=$(probleme ws)
wert() { echo "s/^        mSlopeAhead = mSlopeHere;/        mSlopeHere = $1; mAspect = $2;\n&/"; }
klein="s/^        if (dc.getWidth() < s.screenWidth .*/        if (true) {/;/function drawSmall/,\$ s/var h = dc.getHeight();/var h = 151;/" # Drittel der Seite
bild ohne-gps 0 25
export POS=1
bild server 5 45 # ohne Laserdaten: Werte vom Server
ort=$(hier 47.3515 11.0945) # über der Rauthhütte, mit Laserdaten
bild laser 5 30 "$ort"
bild eins 5 30 "$ort;$bericht"
bild zwei 5 30 "$ort;$(probleme ns we);$(wert 32 7)"
bild drei 5 30 "$ort;$(probleme ws pw gl);$(wert 41 1)"
bild vier 5 30 "$ort;$(probleme ns ws pw co);$(wert 37 5)"
bild nichts 5 30 "$ort;$(probleme ws);$(wert 41 1);s/^        var out = \[\] as Array<String>;/&\n        if (true) { return out; }/"
bild flach 5 30 "$ort;$(probleme ws pw);$(wert 3 -1)"
bild hinweis 5 30 "$ort;$(probleme ws pw);$(wert 41 4);s/^        return mAltOk ? .*/        return \"Steilhang oberhalb\";/"
bild quellen 5 30 "$ort;$bericht;s/const SOURCE_S = 6;/const SOURCE_S = 600;/"
bild klein 5 30 "$ort;$klein"
bild grob 5 45 "s/^        var on = mTick % 6 < 3;/        var on = true;/;s/if (on \&\& altOff() \&\& mBulletin != null) { return .*//" # Hinweis auf grobe Daten dauerhaft
bild klein-server 5 45 "$klein"
# Nachladen aus dem Branch kacheln, erst nur fünf Stück, dann Ende der Tour nach 30 s: alles gelöscht, wieder grobe Werte
muster="$(hier 47.205388 11.01);s/const RADIUS = 5;/const RADIUS = 1;/"
bild nachgeladen 5 40 "$muster"
bild laedt 5 14 "$muster;s/if (mTick % 12 < 3 /if (true /"
bild tour-ende 5 55 "$muster;s/^        SkimateField.compute(info);/&\n        if (mTick == 30) { onTimerReset(); }/"
zaehl='s/^            gCount += 1;/&\n            if (gCount % 20 == 1 || gMissing <= 1) { System.println("KACHEL geladen " + gCount + ", fehlen noch " + (gMissing - 1) + " von " + gAround + ", Speicher " + System.getSystemStats().usedMemory \/ 1024 + " von " + System.getSystemStats().totalMemory \/ 1024 + " kB, s=" + System.getTimer() \/ 1000); }/'
bild glungezer 5 260 "$(hier 47.205837 11.530132);$zaehl" # voller Umkreis, erwartet 41° Nordost
bild wildspitze 5 45 "$(hier 46.882578 10.86404);$zaehl"  # andere Gegend: Fernes fliegt raus, erwartet 40° Süd
