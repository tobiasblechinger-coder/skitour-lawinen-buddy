import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Eigene Spur dieser Aktivität, nur im Speicher der Uhr: Punkte alle 10 m, bei langen Touren werden ältere ausgedünnt.
module Spur {

    const MAX = 600;
    const KEEP = 150;          // die jüngsten Punkte bleiben beim Ausdünnen vollständig
    const STEP_M = 10;
    const GAP_M = 100;         // größerer Sprung (Pause, GPS weg): keine Linie dazwischen
    const M_LAT = 111195.0d;

    var gX as Array<Number> = [] as Array<Number>;   // Meter ab dem ersten Punkt, ost und nord
    var gY as Array<Number> = [] as Array<Number>;
    var gGap as Array<Boolean> = [] as Array<Boolean>; // vor diesem Punkt ist eine Lücke
    var gLat0 as Double = 0.0d;
    var gLon0 as Double = 0.0d;
    var gKx as Double = 1.0d;
    var gThin as Number = STEP_M;

    function clear() as Void {
        gX = [] as Array<Number>;
        gY = [] as Array<Number>;
        gGap = [] as Array<Boolean>;
        gThin = STEP_M;
    }

    function add(lat as Double, lon as Double) as Void {
        var n = gX.size();
        if (n == 0) {
            gLat0 = lat;
            gLon0 = lon;
            gKx = M_LAT * Math.cos(Math.toRadians(lat));
        }
        var x = Math.round((lon - gLon0) * gKx).toNumber();
        var y = Math.round((lat - gLat0) * M_LAT).toNumber();
        var gap = n == 0;
        if (n > 0) {
            var d = far(x - gX[n - 1], y - gY[n - 1]);
            if (d < STEP_M) { return; }
            gap = d > GAP_M;
        }
        if (n >= MAX) { thin(); }
        gX.add(x);
        gY.add(y);
        gGap.add(gap);
    }

    function far(dx as Number, dy as Number) as Float {
        return Math.sqrt(dx.toFloat() * dx + dy.toFloat() * dy).toFloat();
    }

    // Ältere Punkte auf größeren Abstand bringen, bis wieder ein Viertel frei ist. Lücken bleiben Lücken.
    function thin() as Void {
        while (gX.size() > MAX * 3 / 4) {
            gThin = gThin * 5 / 4;
            var x = [] as Array<Number>;
            var y = [] as Array<Number>;
            var g = [] as Array<Boolean>;
            var n = gX.size();
            for (var k = 0; k < n; k++) {
                var m = x.size();
                // weglassen, wenn der nächste Punkt vom letzten behaltenen nicht weiter als gThin weg ist
                if (k > 0 && k < n - KEEP && !gGap[k] && !gGap[k + 1] && far(gX[k + 1] - x[m - 1], gY[k + 1] - y[m - 1]) <= gThin) { continue; }
                x.add(gX[k]);
                y.add(gY[k]);
                g.add(gGap[k]);
            }
            gX = x;
            gY = y;
            gGap = g;
            if (gThin > 2000) { return; }
        }
    }

    // Blaue Linie mit dunklem Rand, damit sie auf jeder Farbe zu sehen ist, bis zur eigenen Position.
    function draw(dc as Graphics.Dc, pos as Array) as Void {
        if (gX.size() == 0) { return; }
        var l = visible((((pos[1] as Double) - gLon0) * gKx).toFloat(), (((pos[0] as Double) - gLat0) * M_LAT).toFloat());
        for (var p = 0; p < 2; p++) {
            dc.setColor(p == 0 ? Graphics.COLOR_BLACK : 0x33BBFF, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(p == 0 ? 8 : 4);
            for (var k = 0; k < l.size(); k += 4) { dc.drawLine(l[k], l[k + 1], l[k + 2], l[k + 3]); }
        }
        dc.setPenWidth(1);
    }

    // Sichtbare Strecken in Bildpunkten [x1, y1, x2, y2, ...]; dx, dy: Position in Metern ab dem ersten Punkt.
    function visible(dx as Float, dy as Float) as Array<Number> {
        var out = [] as Array<Number>;
        var n = gX.size();
        var max = 2 * Sicht.gC + 20;
        var cs = Sicht.gCos * Sicht.gScale;
        var sn = Sicht.gSin * Sicht.gScale;
        var cx = Sicht.gC + 0.5;
        var cy = Sicht.gCy + 0.5;
        var ax = 0;
        var ay = 0;
        var min = 6 / Sicht.gScale; // weit herausgezoomt: Punkte, die aufeinander liegen, auslassen
        var lx = 0;
        var ly = 0;
        for (var k = 0; k < n; k++) {
            var gap = gGap[k];
            if (!gap && k < n - 1 && !gGap[k + 1] && (gX[k] - lx).abs() + (gY[k] - ly).abs() < min) { continue; }
            lx = gX[k];
            ly = gY[k];
            var e = lx - dx;
            var m = ly - dy;
            var bx = (cx + e * cs - m * sn).toNumber();
            var by = (cy - e * sn - m * cs).toNumber();
            if (!gap) { seg(out, ax, ay, bx, by, max); }
            ax = bx;
            ay = by;
        }
        if (far((lx - dx).toNumber(), (ly - dy).toNumber()) <= GAP_M) { seg(out, ax, ay, Sicht.gC, Sicht.gCy, max); }
        return out;
    }

    function seg(out as Array<Number>, ax as Number, ay as Number, bx as Number, by as Number, max as Number) as Void {
        if ((ax < -20 && bx < -20) || (ay < -20 && by < -20) || (ax > max && bx > max) || (ay > max && by > max)) { return; }
        out.addAll([ax, ay, bx, by] as Array<Number>);
    }

    // Nur für Bilder aus dem Simulator (tools/eigen_sim.sh): Aufstieg in Kehren bis zur Position.
    (:debug)
    function demo(lat as Double, lon as Double) as Void {
        if (gX.size() > 0) { return; }
        for (var k = 160; k >= 0; k--) {
            var a = (k / 14) % 2 == 0 ? k % 14 : 14 - k % 14;
            add(lat + k * 4.5 / 111195.0, lon - (k * 1.0 + a * 9.0) / 75300.0);
        }
    }
}
