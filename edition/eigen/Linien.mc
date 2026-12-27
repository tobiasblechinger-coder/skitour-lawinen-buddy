import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Höhenlinien und Exposition aus den Höhen in der App (tools/eigen_gelaende.py, Stufen 5 bis 7).
// Um die Position wird ein Fenster gerechnet, verteilt über mehrere Aufrufe; gezeichnet wird nur ein fertiges.
module Linien {

    const TH = 60;             // Höhenpunkte je Kachelseite
    const STUFE = 5;
    const ROWS_PER_CALL = 8;
    const SEGS_PER_CALL = 250;
    const HALF = [19, 20, 19] as Array<Number>;   // halbe Fensterbreite in Punkten zu 20, 40, 80 m
    const EVERY = [20, 50, 100] as Array<Number>; // Abstand der Linien in Höhenmetern

    var gWin as Array<Number>? = null;            // [stufe, mitteX, mitteY]
    // Je Zeile Strecken zu 7 Bytes: Spalte, x1, y1, x2, y2 (0..200 in der Zelle, bergab liegt rechts), Höhe / Abstand,
    // Merkmale (1 dunkel zeichnen, 2 Strich talwärts, 4 volle 100 m, bei 1 km volle 200 m)
    var gRows as Array<ByteArray> = [] as Array<ByteArray>;

    var gNew as Array<Number>? = null;
    var gNewRows as Array<ByteArray> = [] as Array<ByteArray>;
    var gPrev as Array<Number>? = null;           // Höhen der letzten Punktzeile
    var gTiles as Dictionary<String, ByteArray> = {} as Dictionary<String, ByteArray>;
    var gNear as Dictionary<String, ByteArray> = {} as Dictionary<String, ByteArray>; // Kacheln um die Position, höchstens vier

    // Rechenbudget je Bild: Reicht es nicht für alle Linien, bleiben nur die dicken (Kosten gemessen mit Meter.mc).
    const RUN_COST = 160;
    const SEG_COST = 185;
    const BUDGET = 140000; // von 240.000; Kopf, Spur und Reserve kommen dazu
    var gAll as Boolean = true;
    var gDrawn as Number = 0;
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

    function wants(range as Number, lat as Double, lon as Double, m as Number) as Boolean {
        return !ready(range) || Fein.here(lat, lon) != null && off(gWin as Array<Number>, lat, lon) > m;
    }

    function step(range as Number, lat as Double, lon as Double) as Void {
        var lv = Fein.level(range);
        if (!wants(range, lat, lon, 40)) {
            stop();
            return;
        }
        var half = HALF[lv];
        if (gNew == null || (gNew as Array<Number>)[0] != lv || off(gNew as Array<Number>, lat, lon) > 150) {
            stop();
            var st = 20 << lv;
            gNew = [lv, Math.floor(Fein.xOf(lon) / st).toNumber(), Math.floor(Fein.yOf(lat) / st).toNumber()] as Array<Number>;
            gPrev = nodes(-half, half);
        }
        var n = 0; // Strecken in diesem Aufruf
        for (var k = 0; k < ROWS_PER_CALL && n < SEGS_PER_CALL && gNewRows.size() < 2 * half; k++) {
            var dj = gNewRows.size() - half;
            var up = nodes(dj + 1, half);
            var b = row(gPrev as Array<Number>, up, half, EVERY[lv]);
            marks(b, dj, half);
            gNewRows.add(b);
            n += b.size() / 7;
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
        var n = 2 * half + 1;
        var out = new [n] as Array<Number>;
        var i = w[1] - half;
        var j = w[2] + dj;
        var tx = -1;
        var t = null as ByteArray?;
        for (var k = 0; k < n; k++) {
            var z = 0;
            if (i >= 0 && j >= 0) {
                if (i / TH != tx) {
                    tx = i / TH;
                    height(gTiles, w[0], i, j); // lädt die Kachel
                    t = gTiles[(STUFE + w[0]) + "_" + (j / TH) + "_" + tx];
                }
                if (t != null) {
                    var o = 2 * ((j % TH) * TH + i % TH);
                    z = ((t as ByteArray)[o] - 35) * 90 + (t as ByteArray)[o + 1] - 35;
                }
            }
            out[k] = z - 1;
            i += 1;
        }
        return out;
    }

    // Linien in einer Zeile von Zellen zwischen zwei Punktzeilen, noch ohne Merkmale.
    function row(lo as Array<Number>, up as Array<Number>, half as Number, every as Number) as ByteArray {
        var out = []b;
        var a = 0;
        var b = lo[0];
        var c = 0;
        var d = up[0];
        for (var i = 0; i < 2 * half; i++) {
            a = b;
            c = d;
            b = lo[i + 1];
            d = up[i + 1];
            if (a < 0 || b < 0 || c < 0 || d < 0) { continue; }
            var min = a < b ? a : b;
            if (c < min) { min = c; }
            if (d < min) { min = d; }
            var max = a > b ? a : b;
            if (c > max) { max = c; }
            if (d > max) { max = d; }
            for (var l = (min / every + 1) * every; l <= max; l += every) {
                cell(out, i, a - l, b - l, c - l, d - l, l / every);
            }
        }
        return out;
    }

    // Schnitt einer Höhe mit einer Zelle; a, b, c, d = Ecken Südwest, Südost, Nordwest, Nordost über der Linie (ab 0) oder darunter.
    // Punkte der Reihe nach auf Süd-, Ost-, Nord- und Westseite. Bergab soll rechts der Strecke liegen.
    function cell(out as ByteArray, i as Number, a as Number, b as Number, c as Number, d as Number, h as Number) as Void {
        var p = []b;
        if ((a >= 0) != (b >= 0)) { p.addAll([200 * a / (a - b), 0]b); }
        if ((b >= 0) != (d >= 0)) { p.addAll([200, 200 * b / (b - d)]b); }
        if ((c >= 0) != (d >= 0)) { p.addAll([200 * c / (c - d), 200]b); }
        if ((a >= 0) != (c >= 0)) { p.addAll([0, 200 * a / (a - c)]b); }
        if (p.size() == 8 && (a + b + c + d >= 0) != (a >= 0)) { p = [p[0], p[1], p[6], p[7], p[2], p[3], p[4], p[5]]b; } // Sattel: die Mitte entscheidet
        var gx = b - a + d - c;
        var gy = c - a + d - b;
        for (var k = 0; k < p.size(); k += 4) {
            if ((p[k + 2] - p[k]) * gy - (p[k + 3] - p[k + 1]) * gx < 0) {
                out.addAll([i, p[k + 2], p[k + 3], p[k], p[k + 1], h, gx.abs() + gy.abs() > 100 ? 100 : gx.abs() + gy.abs()]b);
            } else {
                out.addAll([i, p[k], p[k + 1], p[k + 2], p[k + 3], h, gx.abs() + gy.abs() > 100 ? 100 : gx.abs() + gy.abs()]b);
            }
        }
    }

    // Merkmale nachtragen; bis hierher steht dort das Gefälle.
    function marks(b as ByteArray, dj as Number, half as Number) as Void {
        var w = gNew as Array<Number>;
        var lv = w[0];
        var every = EVERY[lv];
        var y0 = 2 * (w[2] + dj) + 1;
        var x0 = 2 * (w[1] - half) + 1;
        var phase = w[1] - half + 2 * (w[2] + dj);
        var lut = Fein.lut();
        var tx = -1;
        var ty = -1;
        var t = null as ByteArray?;
        for (var k = 0; k < b.size(); k += 7) {
            // Auf farbigem Grund dunkel, auf schwarzem hell: entscheidet das Farbfeld in der Mitte der Strecke.
            var x = x0 + 2 * b[k] + (b[k + 1] + b[k + 3]) / 200;
            var y = y0 + (b[k + 2] + b[k + 4]) / 200;
            if (x / Fein.T != tx || y / Fein.T != ty) {
                tx = x / Fein.T;
                ty = y / Fein.T;
                t = colors(lv, ty, tx);
            }
            var f = 0;
            if (t != null) {
                var c = lut[(t as ByteArray)[(y % Fein.T) * Fein.T + x % Fein.T]];
                if (c > 0 && c < 9) { f = 1; }
            }
            // Striche: in etwa jeder dritten Zelle, nur wo es merklich bergab geht
            if (lv < 2 && (phase + b[k]) % 3 == 0 && b[k + 6] > (lv == 0 ? 7 : 14)) { f |= 2; }
            if (b[k + 5] * every % (lv == 2 ? 200 : 100) == 0) { f |= 4; }
            b[k + 6] = f;
        }
    }

    function colors(lv as Number, ty as Number, tx as Number) as ByteArray? {
        if (ty < 0 || tx < 0) { return null; }
        var key = lv + "_" + ty + "_" + tx;
        if (gTiles[key] == null) {
            var b = Fein.bytes(lv, ty, tx, Fein.T * Fein.T);
            if (b == null) { return null; }
            gTiles[key] = b as ByteArray;
        }
        return gTiles[key];
    }

    // --- Zeichnen

    function ready(range as Number) as Boolean {
        return gWin != null && (gWin as Array<Number>)[0] == Fein.level(range);
    }

    // Sparsam gerechnet wie Fein.cells: Schrittweiten je 1/200 Zelle in Bildpunkten.
    function draw(dc as Graphics.Dc, pos as Array) as Void {
        var w = gWin as Array<Number>;
        var st = 20 << w[0];
        var half = HALF[w[0]];
        var x0 = ((w[1] - half + 0.5) * st - Fein.xOf(pos[1] as Double)).toFloat();
        var y0 = ((w[2] - half + 0.5) * st - Fein.yOf(pos[0] as Double)).toFloat();
        var cs = Sicht.gCos * Sicht.gScale;
        var sn = Sicht.gSin * Sicht.gScale;
        var r = Sicht.gRange.toFloat();
        gLabels = [] as Array<Array>;
        gDrawn = 0;
        var n = 0; // sichtbare Strecken, geschätzt
        for (var j = 0; j < gRows.size(); j++) {
            var d = (y0 + (j + 0.5) * st - Sicht.gNc) / r;
            if (d > -1 && d < 1) { n += gRows[j].size() * Math.sqrt(1 - d * d); }
        }
        n = n * r / (7 * half * st);
        gAll = Fein.gDrawn * RUN_COST + n * SEG_COST < BUDGET;
        for (var j = 0; j < gRows.size(); j++) {
            var ya = y0 + j * st;
            var lo = ya - Sicht.gNc;
            var ym = lo > 0 ? lo : (lo + st < 0 ? -lo - st : 0.0);
            if (ym >= r) { continue; }
            var lim = Math.sqrt(r * r - ym * ym).toFloat() / st;
            var xc = (Sicht.gEc - x0) / st;
            line1(dc, gRows[j], Sicht.gC + x0 * cs - ya * sn + 0.5, Sicht.gCy - x0 * sn - ya * cs + 0.5, st * cs / 200, -st * sn / 200,
                xc - lim - 1, xc + lim, EVERY[w[0]]);
        }
        dc.setPenWidth(1);
        labels(dc);
    }

    // Eine Zeile: rx, ry linkes Ende, ux, uy Schritt nach Osten (nach Norden: uy, -ux), min, max sichtbare Spalten.
    function line1(dc as Graphics.Dc, b as ByteArray, rx as Float, ry as Float, ux as Float, uy as Float, min as Float, max as Float, every as Number) as Void {
        var pen = -1;
        var all = gAll;
        var drawn = 0;
        var n = b.size();
        for (var k = 0; k < n; k += 7) {
            var i = b[k];
            if (i < min) { continue; }
            if (i > max) { break; }
            var f = b[k + 6];
            if (!all && f < 4) { continue; }
            i *= 200;
            var e = i + b[k + 1];
            var m = b[k + 2];
            var ax = rx + e * ux + m * uy;
            var ay = ry + e * uy - m * ux;
            e = i + b[k + 3];
            m = b[k + 4];
            var bx = rx + e * ux + m * uy;
            var by = ry + e * uy - m * ux;
            if ((f & 5) != pen) {
                pen = f & 5;
                dc.setColor((f & 1) != 0 ? Graphics.COLOR_BLACK : 0xC9D1DB, Graphics.COLOR_TRANSPARENT);
                dc.setPenWidth((f & 4) != 0 ? 4 : 2);
            }
            dc.drawLine(ax, ay, bx, by);
            drawn += 1;
            if (f < 2) { continue; }
            var dx = bx - ax;
            var dy = by - ay;
            var len = dx * dx + dy * dy;
            if (len < 36) { continue; }
            if ((f & 2) != 0) {
                len = 9.0 / Math.sqrt(len);
                var mx = (ax + bx) / 2;
                var my = (ay + by) / 2;
                dc.drawLine(mx, my, mx - dy * len, my + dx * len);
            }
            if ((f & 4) != 0 && k % 2 == 0) { candidate((b[k + 5] as Number) * every, ((ax + bx) / 2).toNumber(), ((ay + by) / 2).toNumber(), dx, dy); }
        }
        gDrawn += drawn;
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
