import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;

// Hangneigung aus Laserdaten, 10-m-Felder, für ein festes Gebiet in der App (tools/eigen_gelaende.py, dort auch das Format).
// Braucht weder Netz noch Server. Außerhalb des Gebiets und jenseits der Grenze gilt die Karte vom Server (EigenMap.mc).
// Um die Position wird ein Fenster gerechnet, je Zeile die Abschnitte gleicher Farbe; gezeichnet wird nur ein fertiges.
module Fein {

    const T = 80;             // Felder je Kachelseite, wie in eigen_gelaende.py
    const KEINE = 91;         // keine Daten
    const ROWS_PER_CALL = 24; // Zeilen je Aufruf (Watchdog)
    const HALF = [35, 39, 39] as Array<Number>; // halbe Fensterbreite in Feldern je Stufe: Radius, Blick nach vorn (Sicht.shiftM) und Reserve

    // Fenster [stufe, mitteX, mitteY] in Feldern, je Zeile [von, bis, farbe, von, bis, farbe, ...], Farben wie SlopeMap.gCodes
    var gWin as Array<Number>? = null;
    var gRuns as Array<ByteArray> = [] as Array<ByteArray>;
    var gReach as Float = 0.0;  // bis zu diesem Abstand von der Fenstermitte gibt es überall Daten

    // Fenster in Arbeit
    var gNew as Array<Number>? = null;
    var gNewRuns as Array<ByteArray> = [] as Array<ByteArray>;
    var gHole as Number = 0;    // Quadrat des Abstands zur nächsten Lücke, in Feldern
    var gTiles as Dictionary<String, ByteArray> = {} as Dictionary<String, ByteArray>;
    var gHereKey as String = "";
    var gHere as ByteArray? = null; // Kachel der Position

    var gLut as ByteArray? = null;  // Wert -> Farbe, 9 = keine Daten
    var gDrawn as Number = 0;

    function level(range as Number) as Number {
        return range <= 200 ? 0 : (range <= 500 ? 1 : 2);
    }

    function stepM(lv as Number) as Number {
        return 10 << lv;
    }

    function xOf(lon as Double) as Double { return (lon - FeinDaten.LON0) * FeinDaten.KX; }
    function yOf(lat as Double) as Double { return (lat - FeinDaten.LAT0) * FeinDaten.KY; }

    function busy() as Boolean { return gNew != null; }

    // Abstand der Position von der Mitte eines Fensters in Metern.
    function off(win as Array<Number>, lat as Double, lon as Double) as Float {
        var st = stepM(win[0]);
        var dx = (xOf(lon) - (win[1] + 0.5) * st).toFloat();
        var dy = (yOf(lat) - (win[2] + 0.5) * st).toFloat();
        return Math.sqrt(dx * dx + dy * dy).toFloat();
    }

    // Kann die Karte mit diesem Radius hier gezeigt werden, mit Daten bis zum Rand?
    function ready(range as Number, lat as Double, lon as Double) as Boolean {
        return gWin != null && (gWin as Array<Number>)[0] == level(range) && off(gWin as Array<Number>, lat, lon) + range <= gReach;
    }

    // Reichen die Daten auch, wenn der Blick nach vorn verschoben ist? e, n: Bildmitte ab der Position.
    function readyAhead(range as Number, lat as Double, lon as Double, e as Float, n as Float) as Boolean {
        if (!ready(range, lat, lon)) { return false; }
        var w = gWin as Array<Number>;
        var st = stepM(w[0]);
        var dx = (xOf(lon) - (w[1] + 0.5) * st).toFloat() + e;
        var dy = (yOf(lat) - (w[2] + 0.5) * st).toFloat() + n;
        return Math.sqrt(dx * dx + dy * dy) + range <= gReach;
    }

    // Neigung im Feld der Position, null ohne Daten.
    function here(lat as Double, lon as Double) as Number? {
        var i = Math.floor(xOf(lon) / 10).toNumber();
        var j = Math.floor(yOf(lat) / 10).toNumber();
        if (i < 0 || j < 0) { return null; }
        var key = "0_" + (j / T) + "_" + (i / T);
        if (!key.equals(gHereKey)) {
            gHere = null;
            gHere = tile(0, j / T, i / T);
            gHereKey = key;
        }
        if (gHere == null) { return null; }
        var v = ((gHere as ByteArray)[(j % T) * T + i % T] as Number) - 35;
        return v == KEINE ? null : (v >= 61 ? v - 61 : v);
    }

    function tile(lv as Number, ty as Number, tx as Number) as ByteArray? {
        var key = lv + "_" + ty + "_" + tx;
        if (gHere != null && key.equals(gHereKey)) { return gHere; }
        if (gTiles[key] != null) { return gTiles[key]; }
        var b = bytes(lv, ty, tx, T * T);
        if (b != null) { gTiles[key] = b as ByteArray; }
        return b;
    }

    // Kachel aus der App laden, null wenn es sie nicht gibt.
    function bytes(stufe as Number, ty as Number, tx as Number, size as Number) as ByteArray? {
        var id = FeinDaten.id(stufe, ty, tx);
        if (id == null) { return null; }
        var b = StringUtil.convertEncodedString(Application.loadResource(id as ResourceId) as String, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY }) as ByteArray;
        return b.size() == size ? b : null;
    }

    // Farbe eines Feldes wie in row(), 0 = schwarzer Grund (auch ohne Daten). cache: Kacheln des Aufrufers.
    function codeAt(cache as Dictionary<String, ByteArray>, lv as Number, i as Number, j as Number) as Number {
        if (i < 0 || j < 0) { return 0; }
        var key = lv + "_" + (j / T) + "_" + (i / T);
        if (cache[key] == null) {
            var b = bytes(lv, j / T, i / T, T * T);
            if (b == null) { return 0; }
            cache[key] = b as ByteArray;
        }
        var c = lut()[((cache[key] as ByteArray)[(j % T) * T + i % T] as Number) - 35] as Number;
        return c == 9 ? 0 : c;
    }

    function stop() as Void {
        gNew = null;
        gNewRuns = [] as Array<ByteArray>;
        gTiles = {} as Dictionary<String, ByteArray>;
    }

    // Einmal je Sekunde: Fenster nachführen.
    function step(range as Number, lat as Double, lon as Double) as Void {
        var lv = level(range);
        var st = stepM(lv);
        if (here(lat, lon) == null) { // hier gibt es keine Laserdaten
            stop();
            return;
        }
        var near = (lv == 2 ? 30 : 20).toFloat();
        if (gWin != null && (gWin as Array<Number>)[0] == lv && off(gWin as Array<Number>, lat, lon) <= near) {
            stop();
            return;
        }
        var half = HALF[lv];
        if (gNew == null || (gNew as Array<Number>)[0] != lv || off(gNew as Array<Number>, lat, lon) > 60) {
            stop();
            gNew = [lv, Math.floor(xOf(lon) / st).toNumber(), Math.floor(yOf(lat) / st).toNumber()] as Array<Number>;
            gHole = half * half;
        }
        for (var k = 0; k < ROWS_PER_CALL && gNewRuns.size() <= 2 * half; k++) {
            gNewRuns.add(row(gNewRuns.size() - half, half));
        }
        if (gNewRuns.size() > 2 * half) {
            gWin = gNew;
            gRuns = gNewRuns;
            gReach = ((Math.sqrt(gHole) - 1) * st).toFloat();
            stop();
        }
    }

    function lut() as ByteArray {
        if (gLut == null) {
            var l = new [92]b;
            for (var v = 0; v < 92; v++) {
                l[v] = v == KEINE ? 9 : (v >= 61 ? 5 : (v >= 45 ? 4 : (v >= 40 ? 3 : (v >= 35 ? 2 : (v >= 30 ? 1 : 0)))));
            }
            gLut = l;
        }
        return gLut as ByteArray;
    }

    // Zeile dj des Fensters in Arbeit. Lücken werden nicht gezeichnet, sondern begrenzen über gHole den Radius.
    function row(dj as Number, half as Number) as ByteArray {
        var w = gNew as Array<Number>;
        var map = lut();
        var out = []b;
        var j = w[2] + dj;
        var i0 = w[1] - half;
        var tx = -1;
        var b = null as ByteArray?;
        var base = 0;
        var code = 0;
        var from = 0;
        var n = 2 * half + 1;
        for (var k = 0; k < n; k++) {
            var i = i0 + k;
            var c = 9;
            if (i >= 0 && j >= 0) {
                if (i / T != tx) {
                    tx = i / T;
                    b = tile(w[0], j / T, tx);
                    base = (j % T) * T - tx * T;
                }
                if (b != null) { c = map[((b as ByteArray)[base + i] as Number) - 35] as Number; }
            }
            if (c == 9) {
                var d2 = dj * dj + (k - half) * (k - half);
                if (d2 < gHole) { gHole = d2; }
            }
            if (c != code) {
                if (code > 0 && code < 9) { out.addAll([from, k - 1, code]b); }
                code = c;
                from = k;
            }
        }
        if (code > 0 && code < 9) { out.addAll([from, n - 1, code]b); }
        return out;
    }

    // Farbige Flächen aus dem Fenster, Blick aus Sicht. false = nichts zu zeichnen.
    function draw(dc as Graphics.Dc, pos as Array) as Boolean {
        gDrawn = 0;
        cells(dc, Sicht.gRange.toFloat(), xOf(pos[1] as Double), yOf(pos[0] as Double));
        return gDrawn > 0;
    }

    function cells(dc as Graphics.Dc, r as Float, px as Double, py as Double) as Void {
        var w = gWin as Array<Number>;
        var st = stepM(w[0]);
        var half = HALF[w[0]];
        var x0 = ((w[1] - half) * st - px).toFloat(); // Südwestecke des Fensters, Meter ab Position
        var y0 = ((w[2] - half) * st - py).toFloat();
        var cols = [0, 0xFFDD00, 0xFF8800, 0xFF0000, 0xAA00FF, SlopeMap.runoutColor()];
        var eps = 0.7 / Sicht.gScale; // hauchdünne Überlappung gegen Ritzen zwischen gedrehten Zeilen
        for (var j = 0; j < gRuns.size(); j++) {
            var ya = y0 + j * st;
            var yb = ya + st;
            var lo = ya - Sicht.gNc;
            var ym = lo > 0 ? lo : (lo + st < 0 ? -lo - st : 0.0); // Abstand der Zeile von der Bildmitte
            if (ym >= r) { continue; }
            var lim = Math.sqrt(r * r - ym * ym).toFloat() + 2;
            var runs = gRuns[j];
            for (var k = 0; k < runs.size(); k += 3) {
                var xa = x0 + (runs[k] as Number) * st;
                var xb = x0 + ((runs[k + 1] as Number) + 1) * st + eps;
                if (xa < Sicht.gEc - lim) { xa = Sicht.gEc - lim; }
                if (xb > Sicht.gEc + lim) { xb = Sicht.gEc + lim; }
                if (xa >= xb) { continue; }
                dc.setColor(cols[runs[k + 2] as Number] as Number, Graphics.COLOR_TRANSPARENT);
                dc.fillPolygon([point(xa, ya), point(xb, ya), point(xb, yb + eps), point(xa, yb + eps)]);
                gDrawn += 1;
            }
        }
    }

    function point(e as Float, n as Float) as Graphics.Point2D {
        return [Sicht.px(e, n), Sicht.py(e, n)];
    }
}
