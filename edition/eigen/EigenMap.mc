import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;

// Karten in mehreren Maßstäben. Gerechnet wird in Portionen aus compute(), gezeichnet nur Fertiges (Doppelpuffer).
// Bis 200 m: feines Raster vom Server (25 m, mit Auslauf). Weiter: aus den gespeicherten Kacheln (Tiles.mc), je Zelle die
// steilste Stelle; die kennen keinen Auslauf, dafür geht es ohne Empfang.
// Eine Karte gilt nur, wenn sie an der Position bis zum Rand Daten hat. Lücken sähen aus wie flaches Gelände.
module EigenMap {

    const ZOOMS = [100, 200, 500, 1000]; // Kartenradius in Metern
    const FINE_MAX = 200;
    const N = 25;             // Zellen je Seite der weiten Karte
    const ROWS_PER_CALL = 5;  // Zeilen der weiten Karte je Aufruf (Watchdog)
    const RETRY_CALLS = 15;   // fehlt eine Kachel: so viele Aufrufe warten, außer es kommt eine neue dazu

    // Fertige Karten: Raster [lat, lon, schritt, n, ...] und Farbcodes wie SlopeMap.gCodes.
    var gFineGrid as Array? = null;
    var gFineCodes as ByteArray? = null;
    var gWideGrid as Array? = null;
    var gWideCodes as ByteArray? = null;

    // Weite Karte in Arbeit
    var gNewGrid as Array? = null;
    var gNewCodes as ByteArray? = null;
    var gRow as Number = 0;
    var gTiles as Dictionary = {};  // Schlüssel -> Bytes, nur während der Arbeit
    var gTilesRow as Number = 0;    // Kachelzeile, zu der gTiles gehört
    var gWait as Number = 0;
    var gHave as Number = -1;       // Zahl der gespeicherten Kacheln beim letzten Fehlschlag

    function next(range as Number) as Number {
        var i = ZOOMS.indexOf(range);
        return ZOOMS[(i + 1) % ZOOMS.size()] as Number;
    }

    // So weit darf man von der Rastermitte weg sein, damit eine Karte mit diesem Radius bis zum Rand Daten hat.
    function slack(grid as Array, range as Number) as Float {
        var step = grid[2] as Number;
        return ((grid[3] as Number) / 2 * step + step / 5 - range).toFloat();
    }

    function covers(grid as Array?, lat as Double, lon as Double, range as Number) as Boolean {
        return grid != null && Terrain.distance(grid as Array, lat, lon) <= slack(grid as Array, range);
    }

    function wideRange() as Number {
        return gWideGrid == null ? 0 : ((gWideGrid as Array)[2] as Number) * 10;
    }

    // Welcher Radius hier und jetzt gezeigt werden kann: der gewünschte, sonst der nächstbeste, 0 = keine Karte.
    function pick(want as Number, lat as Double, lon as Double) as Number {
        var wide = wideRange();
        if (wide > 0 && !covers(gWideGrid, lat, lon, wide)) { wide = 0; }
        if (want <= FINE_MAX ? covers(gFineGrid, lat, lon, want) : wide == want) { return want; }
        if (want <= FINE_MAX && wide > 0) { return wide; }
        if (covers(gFineGrid, lat, lon, FINE_MAX)) { return FINE_MAX; }
        if (covers(gFineGrid, lat, lon, 100)) { return 100; }
        return wide;
    }

    // Einmal je Sekunde: ein Stück weiterrechnen.
    function step(grid as Array?, want as Number, lat as Double, lon as Double) as Void {
        // Die Farbcodes hängen nicht an der Faustregel, deshalb fest 0: kein neues Rechnen, wenn sich die Stufe ändert.
        if (grid != null && grid != gFineGrid && covers(grid, lat, lon, 100) && SlopeMap.prepare(grid as Array, 0)) {
            gFineGrid = grid;
            gFineCodes = SlopeMap.gCodes;
        }
        if (want > FINE_MAX) {
            stepWide(want, lat, lon);
        } else if (!covers(gFineGrid, lat, lon, want)) {
            stepWide(500, lat, lon); // kein feines Raster, z. B. ohne Empfang
        } else {
            stopWide();
        }
    }

    function stopWide() as Void {
        gNewGrid = null;
        gNewCodes = null;
        gTiles = {};
    }

    function near(grid as Array?, lat as Double, lon as Double, range as Number) as Boolean {
        return grid != null && (grid as Array)[2] == range / 10
            && Terrain.distance(grid as Array, lat, lon) <= slack(grid as Array, range) * 2 / 5;
    }

    function stepWide(range as Number, lat as Double, lon as Double) as Void {
        if (near(gWideGrid, lat, lon, range)) {
            stopWide();
            return;
        }
        if (!near(gNewGrid, lat, lon, range)) {
            if (gWait > 0 && gHave == Tiles.index().size()) {
                gWait -= 1;
                return;
            }
            gNewGrid = [lat, lon, range / 10, N];
            gNewCodes = new [N * N * SlopeMap.SUB * SlopeMap.SUB]b;
            gRow = 0;
            gTiles = {};
        }
        for (var k = 0; k < ROWS_PER_CALL && gRow < N; k++) {
            if (!row(gRow)) { // Kachel fehlt oder hat hier eine Lücke
                stopWide();
                gWait = RETRY_CALLS;
                gHave = Tiles.index().size();
                return;
            }
            gRow += 1;
        }
        if (gRow >= N) {
            gWideGrid = gNewGrid;
            gWideCodes = gNewCodes;
            gWait = 0;
            stopWide();
        }
    }

    // Eine Zeile der weiten Karte: je Zelle vier Stichproben, die steilste zählt. false = nicht überall Daten.
    function row(j as Number) as Boolean {
        var g = gNewGrid as Array;
        var st = g[2] as Number;
        var best = new [N]b;
        for (var q = -1; q <= 1; q += 2) {
            var lat = (g[0] as Double) + ((j - N / 2) * st + q * st / 4) / Terrain.M_PER_DEG;
            if (!sample(lat, st, best)) { return false; }
        }
        var ss = SlopeMap.SUB * SlopeMap.SUB;
        var codes = gNewCodes as ByteArray;
        for (var i = 0; i < N; i++) {
            var v = best[i] as Number;
            var code = v >= 45 ? 4 : (v >= 40 ? 3 : (v >= 35 ? 2 : (v >= 30 ? 1 : 0)));
            for (var t = 0; t < ss; t++) { codes[(j * N + i) * ss + t] = code; }
        }
        return true;
    }

    // Stichproben auf einer geografischen Breite: zwei je Zelle, Höchstwerte nach best.
    function sample(lat as Double, st as Number, best as ByteArray) as Boolean {
        var g = gNewGrid as Array;
        var ty = Math.floor(lat / Tiles.DEG).toNumber();
        var w = Tiles.widthOf(ty);
        var perM = 1.0 / (Terrain.M_PER_DEG * Math.cos(Math.toRadians(g[0] as Double)) * w); // Kachelbreiten je Meter
        var u = (g[1] as Double) / w;
        var tx0 = Math.floor(u).toNumber();
        var f = (u - tx0).toFloat();                 // Lage der Mitte in ihrer Kachel, 0..1
        var fy = ((lat / Tiles.DEG) - ty).toFloat();
        var pm = perM.toFloat();
        var tx = -99999;
        var b = null;
        var n = 0;
        var base = 0;
        for (var k = 0; k < 2 * N; k++) {
            var x = f + ((k / 2 - N / 2) * st + (k % 2 == 0 ? -st / 4 : st / 4)) * pm;
            var d = Math.floor(x).toNumber();
            if (tx0 + d != tx) {
                tx = tx0 + d;
                b = tile(ty, tx);
                if (b == null) { return false; }
                n = Math.sqrt((b as ByteArray).size()).toNumber();
                var r = (fy * n).toNumber();
                base = (r < n ? r : n - 1) * n; // Rundung am Kachelrand
            }
            var v = ((b as ByteArray)[base + ((x - d) * n).toNumber()] as Number) - 48;
            if (v < 0) { return false; } // "-": keine Höhendaten
            if (v > (best[k / 2] as Number)) { best[k / 2] = v; }
        }
        return true;
    }

    // Gespeicherte Kachel als Bytes; im Speicher bleiben nur die der aktuellen Kachelzeile (höchstens zwei).
    function tile(ty as Number, tx as Number) as ByteArray? {
        if (ty != gTilesRow) {
            gTiles = {};
            gTilesRow = ty;
        }
        var key = Tiles.keyOf(ty, tx);
        if (gTiles[key] != null) { return gTiles[key] as ByteArray; }
        if (Tiles.index().indexOf(key) < 0) { return null; }
        var v = Application.Storage.getValue(key);
        if (!(v instanceof Array) || (v as Array).size() != 6) { return null; }
        var b = StringUtil.convertEncodedString((v as Array)[5] as String, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY }) as ByteArray;
        gTiles[key] = b;
        return b;
    }

    // Zeichnet die fertige Karte mit den Mitteln von SlopeMap. Dessen Arbeitsstand wird dafür kurz ausgetauscht.
    function draw(dc as Graphics.Dc, range as Number, pos as Array, heading as Float?, fg as Number) as Void {
        var save = [SlopeMap.gGrid, SlopeMap.gLimit, SlopeMap.gCodes, SlopeMap.gDone];
        var fine = range <= FINE_MAX;
        var grid = (fine ? gFineGrid : gWideGrid) as Array;
        SlopeMap.gGrid = grid;
        SlopeMap.gLimit = 0;
        SlopeMap.gCodes = fine ? gFineCodes : gWideCodes;
        SlopeMap.gDone = (grid[3] as Number) * (grid[3] as Number);
        SlopeMap.gRange = range.toFloat();
        SlopeMap.draw(dc, grid, pos, heading, fg, 0);
        SlopeMap.gGrid = save[0] as Array?;
        SlopeMap.gLimit = save[1] as Number;
        SlopeMap.gCodes = save[2] as ByteArray?;
        SlopeMap.gDone = save[3] as Number;
    }
}
