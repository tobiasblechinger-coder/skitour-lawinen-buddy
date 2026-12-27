import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Höhenlinien und Exposition aus den Höhen in der App (tools/eigen_gelaende.py, Stufen 5 bis 7).
// Um die Position wird ein Fenster gerechnet, verteilt über mehrere Aufrufe; gezeichnet wird nur ein fertiges.
module Linien {

    const TH = 60;             // Höhenpunkte je Kachelseite
    const STUFE = 5;
    const ROWS_PER_CALL = 8;
    const HALF = [19, 20, 19] as Array<Number>;   // halbe Fensterbreite in Punkten zu 20, 40, 80 m
    const EVERY = [20, 50, 100] as Array<Number>; // Abstand der Linien in Höhenmetern

    var gWin as Array<Number>? = null;            // [stufe, mitteX, mitteY]
    // Je Zeile Strecken zu 7 Bytes: Spalte, x1, y1, x2, y2 (0..200 in der Zelle, bergab liegt rechts), Höhe / Abstand,
    // Merkmale (1 dunkel zeichnen, 2 Strich talwärts, 4 volle 100 m)
    var gRows as Array<ByteArray> = [] as Array<ByteArray>;

    var gNew as Array<Number>? = null;
    var gNewRows as Array<ByteArray> = [] as Array<ByteArray>;
    var gPrev as Array<Number>? = null;           // Höhen der letzten Punktzeile
    var gTiles as Dictionary<String, ByteArray> = {} as Dictionary<String, ByteArray>;
    var gNear as Dictionary<String, ByteArray> = {} as Dictionary<String, ByteArray>; // Kacheln um die Position, höchstens vier

    var gLabels as Array<Array> = [] as Array<Array>; // Beschriftungen: [höhe, güte, x, y, winkel]

    // --- Höhen

    function height(cache as Dictionary<String, ByteArray>, lv as Number, i as Number, j as Number) as Number? {
        if (i < 0 || j < 0) { return null; }
        var key = (STUFE + lv) + "_" + (j / TH) + "_" + (i / TH);
        if (cache[key] == null) {
            var b = Fein.bytes(STUFE + lv, j / TH, i / TH, 2 * TH * TH);
            if (b == null) { return null; }
            cache[key] = b as ByteArray;
        }
        var t = cache[key] as ByteArray;
        var k = 2 * ((j % TH) * TH + i % TH);
        var z = ((t[k] as Number) - 35) * 90 + (t[k + 1] as Number) - 35;
        return z == 0 ? null : z - 1;
    }

    // Exposition 0..7 (N, NO, …) aus den vier Höhenpunkten um die Position (20 x 20 m), null ohne Daten.
    function aspect(lat as Double, lon as Double) as Number? {
        var i = Math.floor(Fein.xOf(lon) / 20 - 0.5).toNumber();
        var j = Math.floor(Fein.yOf(lat) / 20 - 0.5).toNumber();
        if (gNear.size() > 4) { gNear = {} as Dictionary<String, ByteArray>; }
        var a = height(gNear, 0, i, j);
        var b = height(gNear, 0, i + 1, j);
        var c = height(gNear, 0, i, j + 1);
        var d = height(gNear, 0, i + 1, j + 1);
        if (a == null || b == null || c == null || d == null) { return null; }
        var gx = (b - a) + (d - c);
        var gy = (c - a) + (d - b);
        if (gx == 0 && gy == 0) { return -1; }
        var az = Math.toDegrees(Math.atan2(-gx, -gy)) + 382.5;
        return (az / 45).toNumber() % 8;
    }

    // --- Fenster

    function busy() as Boolean { return gNew != null; }

    function stop() as Void {
        gNew = null;
        gNewRows = [] as Array<ByteArray>;
        gPrev = null;
        gTiles = {} as Dictionary<String, ByteArray>;
    }

    function off(w as Array<Number>, lat as Double, lon as Double) as Float {
        var st = 20 << w[0];
        var dx = (Fein.xOf(lon) - (w[1] + 0.5) * st).toFloat();
        var dy = (Fein.yOf(lat) - (w[2] + 0.5) * st).toFloat();
        return Math.sqrt(dx * dx + dy * dy).toFloat();
    }

    function step(range as Number, lat as Double, lon as Double) as Void {
        var lv = Fein.level(range);
        if (gWin != null && (gWin as Array<Number>)[0] == lv && off(gWin as Array<Number>, lat, lon) <= 40) {
            stop();
            return;
        }
        var half = HALF[lv];
        if (gNew == null || (gNew as Array<Number>)[0] != lv || off(gNew as Array<Number>, lat, lon) > 100) {
            stop();
            var st = 20 << lv;
            gNew = [lv, Math.floor(Fein.xOf(lon) / st).toNumber(), Math.floor(Fein.yOf(lat) / st).toNumber()] as Array<Number>;
            gPrev = nodes(-half, half);
        }
        for (var k = 0; k < ROWS_PER_CALL && gNewRows.size() < 2 * half; k++) {
            var up = nodes(gNewRows.size() - half + 1, half);
            gNewRows.add(row(gPrev as Array<Number>, up, gNewRows.size() - half, half));
            gPrev = up;
        }
        if (gNewRows.size() >= 2 * half) {
            gWin = gNew;
            gRows = gNewRows;
            stop();
        }
    }

    // Eine Zeile Höhenpunkte, -1 = keine Daten.
    function nodes(dj as Number, half as Number) as Array<Number> {
        var w = gNew as Array<Number>;
        var out = new [2 * half + 1] as Array<Number>;
        for (var k = 0; k <= 2 * half; k++) {
            var z = height(gTiles, w[0], w[1] - half + k, w[2] + dj);
            out[k] = z == null ? -1 : z;
        }
        return out;
    }

    // Linien in einer Zeile von Zellen zwischen zwei Punktzeilen.
    function row(lo as Array<Number>, up as Array<Number>, dj as Number, half as Number) as ByteArray {
        var out = []b;
        var every = EVERY[(gNew as Array<Number>)[0]];
        for (var i = 0; i < 2 * half; i++) {
            var a = lo[i];
            var b = lo[i + 1];
            var c = up[i];
            var d = up[i + 1];
            if (a < 0 || b < 0 || c < 0 || d < 0) { continue; }
            var min = a < b ? a : b;
            if (c < min) { min = c; }
            if (d < min) { min = d; }
            var max = a > b ? a : b;
            if (c > max) { max = c; }
            if (d > max) { max = d; }
            for (var l = (min / every + 1) * every; l <= max; l += every) {
                cell(out, [a, b, c, d] as Array<Number>, l, i, dj, half);
            }
        }
        return out;
    }

    // Schnitt einer Höhe mit einer Zelle; z = Ecken Südwest, Südost, Nordwest, Nordost.
    function cell(out as ByteArray, z as Array<Number>, l as Number, i as Number, dj as Number, half as Number) as Void {
        var a = z[0] >= l;
        var b = z[1] >= l;
        var c = z[2] >= l;
        var d = z[3] >= l;
        var p = [] as Array<Array<Number> >;
        if (a != b) { p.add([part(z[0], z[1], l), 0] as Array<Number>); }     // Süd
        if (b != d) { p.add([200, part(z[1], z[3], l)] as Array<Number>); }   // Ost
        if (c != d) { p.add([part(z[2], z[3], l), 200] as Array<Number>); }   // Nord
        if (a != c) { p.add([0, part(z[0], z[2], l)] as Array<Number>); }     // West
        if (p.size() == 2) {
            line(out, p[0], p[1], z, l, i, dj, half);
        } else if (p.size() == 4) { // Sattel: die Mitte entscheidet, welche Ecken zusammengehören
            if (((z[0] + z[1] + z[2] + z[3]) >= 4 * l) == a) {
                line(out, p[0], p[1], z, l, i, dj, half);
                line(out, p[2], p[3], z, l, i, dj, half);
            } else {
                line(out, p[0], p[3], z, l, i, dj, half);
                line(out, p[1], p[2], z, l, i, dj, half);
            }
        }
    }

    function part(z1 as Number, z2 as Number, l as Number) as Number {
        return 200 * (l - z1) / (z2 - z1);
    }

    function line(out as ByteArray, p as Array<Number>, q as Array<Number>, z as Array<Number>, l as Number, i as Number, dj as Number, half as Number) as Void {
        var w = gNew as Array<Number>;
        var gx = z[1] - z[0] + z[3] - z[2];
        var gy = z[2] - z[0] + z[3] - z[1];
        if ((q[0] - p[0]) * gy - (q[1] - p[1]) * gx < 0) { // bergab soll rechts liegen
            var t = p;
            p = q;
            q = t;
        }
        // Auf farbigem Grund dunkel, auf schwarzem hell: entscheidet das Farbfeld in der Mitte der Strecke.
        var x = 2 * (w[1] - half + i) + 1 + (p[0] + q[0]) / 200;
        var y = 2 * (w[2] + dj) + 1 + (p[1] + q[1]) / 200;
        var f = Fein.codeAt(gTiles, w[0], x, y) > 0 ? 1 : 0;
        // Striche: in etwa jeder dritten Zelle, nur wo es merklich bergab geht
        if (w[0] < 2 && (w[1] + i + 2 * (w[2] + dj)) % 3 == 0 && gx * gx + gy * gy > (w[0] == 0 ? 36 : 144)) { f |= 2; }
        if (l % 100 == 0) { f |= 4; }
        out.addAll([i, p[0], p[1], q[0], q[1], l / EVERY[w[0]], f]b);
    }

    // --- Zeichnen

    function ready(range as Number) as Boolean {
        return gWin != null && (gWin as Array<Number>)[0] == Fein.level(range);
    }

    function draw(dc as Graphics.Dc, pos as Array) as Void {
        var w = gWin as Array<Number>;
        var st = 20 << w[0];
        var half = HALF[w[0]];
        var x0 = ((w[1] - half + 0.5) * st - Fein.xOf(pos[1] as Double)).toFloat();
        var y0 = ((w[2] - half + 0.5) * st - Fein.yOf(pos[0] as Double)).toFloat();
        var r = Sicht.gRange.toFloat();
        gLabels = [] as Array<Array>;
        for (var j = 0; j < gRows.size(); j++) {
            var lo = y0 + j * st - Sicht.gNc;
            var ym = lo > 0 ? lo : (lo + st < 0 ? -lo - st : 0.0);
            if (ym >= r) { continue; }
            var lim = Math.sqrt(r * r - ym * ym).toFloat();
            var rows = gRows[j];
            for (var k = 0; k < rows.size(); k += 7) {
                var x = x0 + (rows[k] as Number) * st;
                if (x + st < Sicht.gEc - lim || x > Sicht.gEc + lim) { continue; }
                one(dc, rows, k, x, y0 + j * st, st / 200.0, EVERY[w[0]]);
            }
        }
        dc.setPenWidth(1);
        labels(dc);
    }

    function one(dc as Graphics.Dc, rows as ByteArray, k as Number, x as Float, y as Float, u as Float, every as Number) as Void {
        var e1 = x + (rows[k + 1] as Number) * u;
        var n1 = y + (rows[k + 2] as Number) * u;
        var e2 = x + (rows[k + 3] as Number) * u;
        var n2 = y + (rows[k + 4] as Number) * u;
        var ax = Sicht.px(e1, n1);
        var ay = Sicht.py(e1, n1);
        var bx = Sicht.px(e2, n2);
        var by = Sicht.py(e2, n2);
        var f = rows[k + 6] as Number;
        dc.setColor((f & 1) != 0 ? Graphics.COLOR_BLACK : 0xC9D1DB, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth((f & 4) != 0 ? 4 : 2);
        dc.drawLine(ax, ay, bx, by);
        if (f < 2) { return; }
        var dx = (bx - ax).toFloat();
        var dy = (by - ay).toFloat();
        var len = Math.sqrt(dx * dx + dy * dy).toFloat();
        if (len < 6) { return; }
        var mx = (ax + bx) / 2;
        var my = (ay + by) / 2;
        if ((f & 2) != 0) {
            dc.setPenWidth(3);
            dc.drawLine(mx, my, mx - Math.round(dy / len * 9).toNumber(), my + Math.round(dx / len * 9).toNumber());
        }
        if ((f & 4) != 0) { candidate((rows[k + 5] as Number) * every, mx, my, dx, dy); }
    }

    // Beste Stelle für die Höhenzahl je 100-m-Linie: zwischen Maßstabskreis und Rand, nicht unter dem Kopf.
    function candidate(h as Number, x as Number, y as Number, dx as Float, dy as Float) as Void {
        var c = Sicht.gC;
        var r = Math.sqrt((x - c) * (x - c) + (y - c) * (y - c));
        if (r > c * 82 / 100 || y < c * 55 / 100 || y > c * 175 / 100) { return; }
        var ring = Math.sqrt((x - c) * (x - c) + (y - Sicht.gCy) * (y - Sicht.gCy));
        var score = (ring - c * 0.72).abs();
        if (score > c * 0.17) { return; }
        var best = null;
        for (var k = 0; k < gLabels.size(); k++) {
            if (gLabels[k][0] == h) { best = gLabels[k]; }
        }
        if (best == null) {
            if (gLabels.size() >= 4) { return; }
            best = [h, 9999.0, 0, 0, 0.0];
            gLabels.add(best);
        }
        if (score < (best[1] as Float)) {
            best[1] = score;
            best[2] = x;
            best[3] = y;
            var w = Math.toDegrees(Math.atan2(-dy, dx)).toFloat(); // gegen den Uhrzeigersinn, Schrift nie auf dem Kopf
            best[4] = w > 90 ? w - 180 : (w < -90 ? w + 180 : w);
        }
    }

    function labels(dc as Graphics.Dc) as Void {
        for (var k = 0; k < gLabels.size(); k++) {
            var a = gLabels[k];
            var frei = true;
            for (var m = 0; m < k; m++) {
                var dx = (a[2] as Number) - (gLabels[m][2] as Number);
                var dy = (a[3] as Number) - (gLabels[m][3] as Number);
                if (dx * dx + dy * dy < 4900) { frei = false; }
            }
            if (frei) { label(dc, a[2] as Number, a[3] as Number, a[4] as Float, (a[0] as Number).format("%d")); }
        }
    }

    function label(dc as Graphics.Dc, x as Number, y as Number, w as Float, s as String) as Void {
        var font = Horizon.font(Horizon.F_LABEL);
        if (!(dc has :drawAngledText) || !(font instanceof Graphics.VectorFont)) {
            SlopeMap.label(dc, x, y, s, font, Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
            return;
        }
        var hw = dc.getTextWidthInPixels(s, font) / 2.0 + 5;
        var hh = dc.getFontHeight(font) * 0.42;
        var cw = Math.cos(Math.toRadians(w)).toFloat();
        var sw = Math.sin(Math.toRadians(w)).toFloat();
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon([corner(x, y, -hw, -hh, cw, sw), corner(x, y, hw, -hh, cw, sw), corner(x, y, hw, hh, cw, sw), corner(x, y, -hw, hh, cw, sw)]);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawAngledText(x, y, font as Graphics.VectorFont, s, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER, w);
    }

    function corner(x as Number, y as Number, a as Float, b as Float, cw as Float, sw as Float) as Graphics.Point2D {
        return [Math.round(x + a * cw + b * sw).toNumber(), Math.round(y - a * sw + b * cw).toNumber()];
    }
}
