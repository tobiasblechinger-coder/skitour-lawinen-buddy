import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;

// Rechenschritte messen, nur im Simulator (tools/eigen_sim.sh messen): Derselbe Aufruf läuft in jedem Bild einmal öfter, bis die
// Schutzabschaltung greift. Verbrauch eines Aufrufs = 240.000 / erreichte Zahl.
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
        System.println("METER " + what + " " + f.mZoom + " n=" + gN + " Flächen=" + Fein.gDrawn + " Linien=" + Linien.gDrawn + " Speicher=" + System.getSystemStats().usedMemory / 1024);
        for (var k = 0; k < gN; k++) {
            if (what.equals("bild")) {
                f.drawMap(dc, f.mZoom, Graphics.COLOR_WHITE);
            } else if (what.equals("flaechen")) {
                Fein.draw(dc, ll);
            } else if (what.equals("linien")) {
                Linien.draw(dc, ll);
            } else if (what.equals("fenster")) { // erster Schritt: mit Laden der Kacheln
                Fein.stop();
                var w = Fein.gWin;
                Fein.gWin = null;
                Fein.step(f.mZoom, ll[0] as Double, ll[1] as Double);
                Fein.stop();
                Fein.gWin = w;
            } else {
                Linien.stop();
                var v = Linien.gWin;
                Linien.gWin = null;
                Linien.step(f.mZoom, ll[0] as Double, ll[1] as Double);
                Linien.stop();
                Linien.gWin = v;
            }
        }
    }
}
