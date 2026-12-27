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
    const CELLS_PER_CALL = 2150; // Felder je Aufruf (Watchdog)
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

    function stop() as Void {
        gNew = null;
        gNewRuns = [] as Array<ByteArray>;
        gTiles = {} as Dictionary<String, ByteArray>;
    }

    // Fehlt ein passendes Fenster, oder ist die Position zu weit von seiner Mitte weg?
    function wants(range as Number, lat as Double, lon as Double) as Boolean {
        var lv = level(range);
        return gWin == null || (gWin as Array<Number>)[0] != lv || off(gWin as Array<Number>, lat, lon) > (lv == 2 ? 30 : 20);
    }

    // Einmal je Sekunde: Fenster nachführen.
    function step(range as Number, lat as Double, lon as Double) as Void {
        var lv = level(range);
        var st = stepM(lv);
        if (here(lat, lon) == null) { // hier gibt es keine Laserdaten
            stop();
            return;
        }
        if (!wants(range, lat, lon)) {
            stop();
            return;
        }
        var half = HALF[lv];
        if (gNew == null || (gNew as Array<Number>)[0] != lv || off(gNew as Array<Number>, lat, lon) > 60) {
            stop();
            gNew = [lv, Math.floor(xOf(lon) / st).toNumber(), Math.floor(yOf(lat) / st).toNumber()] as Array<Number>;
            gHole = half * half;
        }
        for (var k = CELLS_PER_CALL / (2 * half + 1); k > 0 && gNewRuns.size() <= 2 * half; k--) {
            gNewRuns.add(row(gNewRuns.size() - half, half));
        }
        if (gNewRuns.size() > 2 * half) {
            gWin = gNew;
            gRuns = gNewRuns;
            gReach = ((Math.sqrt(gHole) - 1) * st).toFloat();
            stop();
        }
    }

    // Farbe je gespeichertem Zeichen (35 + Wert).
    function lut() as ByteArray {
        if (gLut == null) {
            var l = new [127]b;
            for (var v = 0; v < 92; v++) {
                l[35 + v] = v == KEINE ? 9 : (v >= 61 ? 5 : (v >= 45 ? 4 : (v >= 40 ? 3 : (v >= 35 ? 2 : (v >= 30 ? 1 : 0)))));
            }
            gLut = l;
        }
        return gLut as ByteArray;
    }

    // Zeile dj des Fensters in Arbeit, Kachel für Kachel. Lücken werden nicht gezeichnet, sondern begrenzen über gHole den Radius.
    // Abschnitte dürfen übereinander liegen (Gelb durchgehend, Orange darauf): ein Drittel weniger zu zeichnen. Innere stehen vor
    // äußeren, gezeichnet wird deshalb von hinten.
    function row(dj as Number, half as Number) as ByteArray {
        var w = gNew as Array<Number>;
        var map = lut();
        var out = []b;
        var j = w[2] + dj;
        var i0 = w[1] - half;
        var code = 0;                              // Farbe zuletzt = oberste im Stapel
        var sc = [0, 0, 0, 0, 0, 0, 0]b;           // Stapel: Farbe, Anfang
        var sf = [0, 0, 0, 0, 0, 0, 0]b;
        var sp = 0;
        var n = 2 * half + 1;
        var k = 0;
        while (k < n) {
            var i = i0 + k;
            var b = null as ByteArray?;
            var end = i < 0 ? k - i : k + T - i % T;
            if (end > n) { end = n; }
            if (i >= 0 && j >= 0) { b = tile(w[0], j / T, i / T); }
            var o = (j % T) * T + i % T - k;
            for (; k < end; k++) {
                var c = b == null ? 9 : map[b[o + k]];
                if (c == code) { continue; }
                if (c == 9) {
                    var d2 = dj * dj + (k - half) * (k - half);
                    if (d2 < gHole) { gHole = d2; }
                    c = 0;
                    if (code == 0) { continue; }
                }
                var m = sp;
                while (m >= 0 && sc[m] != c) { m -= 1; }
                if (m < 0) {
                    sp += 1;
                    sc[sp] = c;
                    sf[sp] = k;
                } else {
                    for (; sp > m; sp--) { out.addAll([sf[sp], k - 1, sc[sp]]b); }
                }
                code = c;
            }
        }
        for (; sp > 0; sp--) { out.addAll([sf[sp], n - 1, sc[sp]]b); }
        return out;
    }

    // Farbige Flächen aus dem Fenster, Blick aus Sicht. false = nichts zu zeichnen.
    function draw(dc as Graphics.Dc, pos as Array) as Boolean {
        gDrawn = 0;
        cells(dc, Sicht.gRange.toFloat(), xOf(pos[1] as Double), yOf(pos[0] as Double));
        return gDrawn > 0;
    }

    // Rechnet je Zeile mit festen Schrittweiten in Bildpunkten: An steilen Stellen sind es bei 500 m und 1 km bis zu 1000 Flächen
    // je Bild, und die Uhr bricht nach 240.000 Rechenschritten ab (Watchdog). Gemessen mit Meter.mc.
    function cells(dc as Graphics.Dc, r as Float, px as Double, py as Double) as Void {
        var w = gWin as Array<Number>;
        var st = stepM(w[0]);
        var half = HALF[w[0]];
        var x0 = ((w[1] - half) * st - px).toFloat(); // Südwestecke des Fensters, Meter ab Position
        var y0 = ((w[2] - half) * st - py).toFloat();
        var cols = [Graphics.COLOR_BLACK, 0xFFDD00, 0xFF8800, 0xFF0000, 0xAA00FF, SlopeMap.runoutColor()];
        var cs = Sicht.gCos * Sicht.gScale;
        var sn = Sicht.gSin * Sicht.gScale;
        var ux = cs * st;                             // ein Feld nach Osten
        var uy = -sn * st;
        var up = st + 0.7 / Sicht.gScale;             // ein Feld nach Norden, hauchdünn überlappend gegen Ritzen
        var vx = -sn * up;
        var vy = -cs * up;
        var nc = Sicht.gNc;
        var xc = (Sicht.gEc - x0) / st;               // Bildmitte in Feldern ab dem Fensterrand
        var last = -1;
        var drawn = 0;
        for (var j = 0; j < gRuns.size(); j++) {
            var ya = y0 + j * st;
            var lo = ya - nc;
            var ym = lo > 0 ? lo : (lo + st < 0 ? -lo - st : 0.0); // Abstand der Zeile von der Bildmitte
            if (ym >= r) { continue; }
            var lim = (Math.sqrt(r * r - ym * ym).toFloat() + 2) / st;
            var min = xc - lim;
            var max = xc + lim;
            var rx = Sicht.gC + x0 * cs - ya * sn + 0.5; // linkes Ende der Zeile
            var ry = Sicht.gCy - x0 * sn - ya * cs + 0.5;
            var runs = gRuns[j];
            var n = runs.size();
            for (var k = n - 3; k >= 0; k -= 3) {
                var a = runs[k];
                if (a >= max) { continue; }
                var b = runs[k + 1] + 1.07;
                if (b <= min) { continue; }
                if (a < min) { a = min; }
                if (b > max) { b = max; }
                var c = runs[k + 2];
                if (c != last) {
                    dc.setColor(cols[c] as Number, Graphics.COLOR_TRANSPARENT);
                    last = c;
                }
                var ax = rx + a * ux;
                var ay = ry + a * uy;
                b -= a;
                var bx = ax + b * ux;
                var by = ay + b * uy;
                dc.fillPolygon([[ax, ay], [bx, by], [bx + vx, by + vy], [ax + vx, ay + vy]]);
                drawn += 1;
            }
        }
        gDrawn = drawn;
    }
}
