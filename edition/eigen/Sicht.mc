import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Blick auf die Karte: rechnet Meter ab der eigenen Position (ost, nord) in Bildpunkte um und zeichnet, was über jeder
// Karte liegt. Die Position muss nicht in der Bildmitte liegen (gCy), siehe EigenField.mAhead.
module Sicht {

    var gC as Number = 227;         // Bildmitte = Radius des Displays
    var gCy as Number = 227;        // Zeile der eigenen Position, Spalte ist immer die Mitte
    var gCos as Float = 1.0;
    var gSin as Float = 0.0;
    var gScale as Float = 1.0;      // Bildpunkte je Meter
    var gRange as Number = 200;     // Meter von der Bildmitte bis zum Rand
    var gEc as Float = 0.0;         // Bildmitte in Metern ab der Position
    var gNc as Float = 0.0;

    function set(dc as Graphics.Dc, range as Number, heading as Float?, ahead as Boolean) as Void {
        gC = dc.getWidth() / 2;
        gRange = range;
        gScale = gC.toFloat() / range;
        var th = heading != null ? heading as Float : 0.0;
        gCos = Math.cos(th).toFloat();
        gSin = Math.sin(th).toFloat();
        var m = ahead ? shiftM(range) : 0.0;
        gCy = gC + Math.round(m * gScale).toNumber();
        gEc = gSin * m;
        gNc = gCos * m;
    }

    // Um so viele Meter liegt die Bildmitte vor der Position, wenn der Pfeil unten steht.
    function shiftM(range as Number) as Float {
        return range * 0.4;
    }

    function px(e as Float, n as Float) as Number {
        return Math.round(gC + (e * gCos - n * gSin) * gScale).toNumber();
    }

    function py(e as Float, n as Float) as Number {
        return Math.round(gCy - (e * gSin + n * gCos) * gScale).toNumber();
    }

    // Richtung nachführen: Zittern bis rund 5° bleibt weg, Drehungen laufen weich, eine Kehre gilt nach der zweiten Messung.
    function smooth(old as Float?, now as Float?, turns as Number) as Float? {
        if (old == null || now == null) { return now; }
        var d = diff(old, now);
        var a = d.abs();
        if (a < 0.09) { return old; }
        if (a > 1.05) { return turns >= 1 ? now : old; }
        return wrap(old + d * (a > 0.5 ? 0.6 : 0.35));
    }

    // Kürzester Weg von a nach b, -Pi bis Pi.
    function diff(a as Float, b as Float) as Float {
        return wrap(b - a);
    }

    function wrap(x as Float) as Float {
        while (x > Math.PI) { x -= 2 * Math.PI; }
        while (x < -Math.PI) { x += 2 * Math.PI; }
        return x.toFloat();
    }

    // Maßstabskreis um die Position, Norden, Pfeil.
    function overlay(dc as Graphics.Dc, heading as Float?, empty as Boolean) as Void {
        var r = gC / 2;
        dc.setPenWidth(5);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(gC, gCy, r);
        dc.setPenWidth(2);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(gC, gCy, r);
        dc.setPenWidth(1);
        var font = Horizon.font(Horizon.F_BOLD);
        SlopeMap.label(dc, gC + (gSin < -0.7 ? -r : r), gCy, (gRange / 2).format("%d") + " m", font, Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        SlopeMap.label(dc, gC - (r * gSin).toNumber(), gCy - (r * gCos).toNumber(), "N", font, Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        if (empty) { // leere Karte (flaches Gelände) nicht wie einen Fehler aussehen lassen
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(gC, gC * 60 / 100, Horizon.font(Horizon.F_BOLD), "kein Hang ab 30°", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        SlopeMap.drawMe(dc, gC, gCy, gC / 9, heading != null ? 0.0 : null, Graphics.COLOR_WHITE);
    }
}
