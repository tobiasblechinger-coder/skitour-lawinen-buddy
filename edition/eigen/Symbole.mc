import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Eigene, einfache Zeichen für die Lawinenprobleme. x, y = Mitte, r = halbe Größe in Bildpunkten.
module Symbole {

    // Linienzug aus Punkten in Hundertsteln von r: [x0, y0, x1, y1, ...]
    function zug(dc as Graphics.Dc, x as Number, y as Number, r as Number, p as Array<Number>) as Void {
        for (var i = 0; i + 3 < p.size(); i += 2) {
            dc.drawLine(x + p[i] * r / 100, y + p[i + 1] * r / 100, x + p[i + 2] * r / 100, y + p[i + 3] * r / 100);
        }
    }

    function draw(dc as Graphics.Dc, t as String, x as Number, y as Number, r as Number) as Void {
        var pen = r * 17 / 100;
        dc.setPenWidth(pen < 2 ? 2 : pen);
        if (t.equals("ns")) {
            flocke(dc, x, y, r);
        } else if (t.equals("ws")) { // Windfahnen
            zug(dc, x, y, r, [-100, -42, 35, -42]);
            zug(dc, x, y, r, [-100, 10, 65, 10]);
            zug(dc, x, y, r, [-70, 62, 25, 62]);
            dc.drawArc(x + 35 * r / 100, y - 72 * r / 100, 30 * r / 100, Graphics.ARC_CLOCKWISE, 150, 265);
            dc.drawArc(x + 65 * r / 100, y - 18 * r / 100, 28 * r / 100, Graphics.ARC_CLOCKWISE, 150, 265);
        } else if (t.equals("pw")) { // schwache Schicht zwischen festen
            zug(dc, x, y, r, [-100, -70, 100, -70]);
            zug(dc, x, y, r, [-100, 75, 100, 75]);
            zug(dc, x, y, r, [-100, 5, -66, -20, -33, 22, 0, -20, 33, 22, 66, -20, 100, 5]);
        } else if (t.equals("we")) { // Tropfen
            dc.fillPolygon([[x, y - r], [x + 60 * r / 100, y + 5 * r / 100], [x - 60 * r / 100, y + 5 * r / 100]]);
            dc.fillCircle(x, y + 32 * r / 100, 66 * r / 100);
        } else if (t.equals("gl")) { // aufgerissene Decke rutscht auf dem Boden
            zug(dc, x, y, r, [-100, -20, 100, 100]);
            zug(dc, x, y, r, [-100, -80, -40, -44]);
            zug(dc, x, y, r, [0, -20, 85, 31, 62, -18]);
            zug(dc, x, y, r, [85, 31, 30, 36]);
        } else if (t.equals("co")) { // überhängende Wechte am Grat
            zug(dc, x, y, r, [-100, 90, -20, -40, 60, -50, 90, -5]);
            zug(dc, x, y, r, [90, -5, 25, -5, 50, 90]);
        }
        dc.setPenWidth(1);
    }

    function flocke(dc as Graphics.Dc, x as Number, y as Number, r as Number) as Void {
        for (var i = 0; i < 6; i++) {
            var a = Math.toRadians(i * 60 - 90);
            var mx = x + (0.55 * r * Math.cos(a)).toNumber();
            var my = y + (0.55 * r * Math.sin(a)).toNumber();
            dc.drawLine(x, y, x + (r * Math.cos(a)).toNumber(), y + (r * Math.sin(a)).toNumber());
            for (var k = -38; k <= 38; k += 76) {
                var b = a + Math.toRadians(k);
                dc.drawLine(mx, my, mx + (0.36 * r * Math.cos(b)).toNumber(), my + (0.36 * r * Math.sin(b)).toNumber());
            }
        }
    }
}
