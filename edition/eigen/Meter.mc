import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;

// Rechenschritte messen, nur im Simulator (tools/eigen_sim.sh messen): Nach dem Aufruf läuft in jedem Bild eine längere leere
// Schleife, bis die Schutzabschaltung greift. Verbrauch = Unterschied zur Messung "leer", in Schleifendurchläufen.
(:debug)
module Meter {
    var gN as Number = 0;
    var gWait as Number = 0;

    function run(f as EigenField, dc as Graphics.Dc, what as String) as Void {
        if (f.mHere == null || f.shownRange() != f.mZoom || !f.fein() || !Linien.ready(f.mZoom)) { return; }
        gWait += 1;
        if (gWait < 3) { return; }
        gN += 1;
        var ll = f.mHere as Array;
        f.mSourceTick = f.mTick; // Quellen mitmessen
        Sicht.set(dc, f.mZoom, f.mHead, true);
        if (what.equals("bild")) {
            f.drawMap(dc, f.mZoom, Graphics.COLOR_WHITE);
        } else if (what.equals("flaechen")) {
            Fein.draw(dc, ll);
        } else if (what.equals("linien")) {
            Linien.draw(dc, ll);
        } else if (what.equals("spur")) {
            Spur.draw(dc, ll);
        }
        System.println("METER " + what + " " + f.mZoom + " n=" + gN + " Flächen=" + Fein.gDrawn + " Linien=" + Linien.gDrawn + (Linien.gAll ? "" : " (nur dicke)") + " Speicher=" + System.getSystemStats().usedMemory / 1024);
        spin();
    }

    // Am Ende von compute(): erster Schritt eines Fensters samt Laden der Kacheln.
    function calc(f as EigenField, what as String) as Void {
        if (f.mHere == null || !f.fein() || !Linien.ready(f.mZoom)) { return; }
        gWait += 1;
        if (gWait < 3) { return; } // die letzte eigene Rechnung nicht mitzählen
        gN += 1;
        var ll = f.mHere as Array;
        if (what.equals("fenster")) {
            var w = Fein.gWin;
            Fein.gWin = null;
            Fein.step(f.mZoom, ll[0] as Double, ll[1] as Double);
            Fein.stop();
            Fein.gWin = w;
        } else {
            var v = Linien.gWin;
            Linien.gWin = null;
            Linien.step(f.mZoom, ll[0] as Double, ll[1] as Double);
            Linien.stop();
            Linien.gWin = v;
        }
        System.println("METER " + what + " " + f.mZoom + " n=" + gN);
        spin();
    }

    function spin() as Void {
        for (var k = gN * 1500; k > 0; k--) {}
    }
}
