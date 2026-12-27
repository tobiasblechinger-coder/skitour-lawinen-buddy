import Toybox.Activity;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Test;

// Prüfungen für den Eigenbau, nur in Test-Builds enthalten (monkeyc -t, siehe tools/eigen_sim.sh).
(:test)
module MapTest {

    const LAT = 46.87d;
    const LON = 11.03d;

    // Raster 25 x 25 zu 25 m, überall dieselbe Neigung; Mitte um north Meter verschoben.
    function grid(deg as Number, north as Number) as Array {
        var b = new [25 * 25 * 3]b;
        for (var k = 0; k < 25 * 25; k++) {
            b[k * 3] = deg + 48;
            b[k * 3 + 1] = 48;
            b[k * 3 + 2] = 48;
        }
        return [lat(north), LON, 25, 25, b, 3];
    }

    function lat(north as Number) as Double {
        return LAT + north / Terrain.M_PER_DEG;
    }

    function reset() as Void {
        EigenMap.stopWide();
        EigenMap.gFineGrid = null;
        EigenMap.gWideGrid = null;
        EigenMap.gWait = 0;
        SlopeMap.gGrid = null;
        clearTiles();
    }

    function clearTiles() as Void {
        var have = Tiles.index();
        while (have.size() > 0) { Tiles.forget(have, have[0] as String); }
        Tiles.gTile = null;
        Tiles.gKey = "";
    }

    // Neun gespeicherte Kacheln um die Position, überall dasselbe Zeichen ("-" = keine Daten).
    function tiles(c as String) as Void {
        var g = c;
        while (g.length() < 6400) { g += g; }
        g = g.substring(0, 6400) as String;
        for (var k = 0; k < 9; k++) {
            var at = Tiles.nextMissing(LAT, LON);
            if (at == null) { return; }
            var id = Tiles.idOf(at[0] as Double, at[1] as Double);
            var w = Tiles.widthOf(id[0]);
            Tiles.save({ "ty" => id[0], "tx" => id[1], "s" => id[0] * Tiles.DEG, "w" => id[1] * w, "h" => Tiles.DEG, "b" => w, "n" => 80, "g" => g }, LAT, LON);
        }
    }

    // Feld ohne Netz: Die Anfrage gilt als unterwegs, dann startet compute() keine weitere.
    function field(g as Array?) as EigenField {
        var f = new EigenField();
        f.mFetching = true;
        f.mLastTry = 0;
        f.mGrid = g;
        return f;
    }

    // n Sekunden, north Meter von der Ausgangsposition; liefert den dann gezeigten Kartenradius (0 = keine Karte).
    function walk(f as EigenField, n as Number, north as Number, speed as Float) as Number {
        var info = new Activity.Info();
        info.currentLocation = new Position.Location({ :latitude => lat(north), :longitude => LON, :format => :degrees });
        info.currentSpeed = speed;
        info.currentHeading = 0.0;
        for (var k = 0; k < n; k++) { f.compute(info); }
        return f.shownRange();
    }
}

(:test)
function startwerte(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    logger.debug("Radius " + f.mZoom);
    return f.mZoom == 200;
}

(:test)
function zoomReihenfolge(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    var s = "";
    for (var k = 0; k < 4; k++) { f.zoomNext(); s += f.mZoom + " "; }
    logger.debug(s);
    return s.equals("500 1000 100 200 ");
}

(:test)
function karteBleibtImGehen(logger as Test.Logger) as Boolean {
    MapTest.reset();
    var f = MapTest.field(MapTest.grid(35, 0));
    if (MapTest.walk(f, 15, 0, 1.5) != 200) { logger.debug("keine Karte im Gehen"); return false; }
    f.mGrid = MapTest.grid(35, 90); // neues Raster: Karte darf keine Sekunde verschwinden
    for (var k = 0; k < 10; k++) {
        if (MapTest.walk(f, 1, 92 + k, 1.0) != 200) { logger.debug("Lücke bei " + k); return false; }
    }
    return EigenMap.gFineGrid == f.mGrid;
}

(:test)
function karteNurMitDatenBisZumRand(logger as Test.Logger) as Boolean {
    MapTest.reset();
    var f = MapTest.field(MapTest.grid(35, 0));
    if (MapTest.walk(f, 15, 100, 1.5) != 200) { return false; }
    var a = MapTest.walk(f, 1, 110, 1.5);  // 200 m reichen nicht mehr, 100 m schon
    var b = MapTest.walk(f, 1, 210, 1.5);  // gar nichts mehr
    logger.debug("bei 110 m: " + a + ", bei 210 m: " + b);
    return a == 100 && b == 0;
}

(:test)
function ohnePositionKeineKarte(logger as Test.Logger) as Boolean {
    MapTest.reset();
    var f = MapTest.field(MapTest.grid(35, 0));
    if (MapTest.walk(f, 15, 0, 1.5) != 200) { return false; }
    f.compute(new Activity.Info());
    return f.shownRange() == 0;
}

// Zelle hier 20°, alles nördlich davon 40°, Blick nach Norden: angezeigt werden darf nur 20°.
(:test)
function nurNeigungHier(logger as Test.Logger) as Boolean {
    MapTest.reset();
    var g = MapTest.grid(20, 0);
    var b = g[4] as ByteArray;
    for (var k = 13 * 25; k < 25 * 25; k++) { b[k * 3] = 40 + 48; }
    var f = MapTest.field(g);
    MapTest.walk(f, 5, 0, 1.5);
    logger.debug("hier " + f.mSlopeHere + " voraus " + f.mSlopeAhead);
    return f.mSlopeHere == 20 && f.mSlopeAhead == 20;
}

// Vollbild, Ton und Vibration hängen alle an present(); das setzt mFieldAlert.
(:test)
function keineHinweiseMitTon(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    f.pushAlert(new SlopeAlert(38, 35, 3, "Steiler Hang voraus"));
    if (!f.mNote.equals("")) { return false; }
    f.pushAlert(new SlopeAlert(38, 35, 3, "Steiler Hang oberhalb"));
    f.pushAlert(new WetAlert(4, 3));
    f.nextAlert();
    return f.mFieldAlert == null && f.mQueue.size() == 0 && f.mNote.equals("NASSSCHNEE");
}

(:test)
function weiteKarteAusKacheln(logger as Test.Logger) as Boolean {
    MapTest.reset();
    MapTest.tiles("S"); // 'S' = 83 = 35° + 48
    var f = MapTest.field(null);
    var s = "";
    var ok = true;
    f.mZoom = 500;
    for (var k = 0; k < 2; k++) {
        var n = 0;
        while (MapTest.walk(f, 1, 0, 1.5) != f.mZoom && n < 20) { n += 1; }
        s += f.mZoom + " m nach " + (n + 1) + " s; ";
        ok = ok && n < 10;
        var c = EigenMap.gWideCodes as ByteArray;
        for (var i = 0; i < c.size(); i++) { ok = ok && c[i] == 2; }
        f.mZoom = 1000;
    }
    logger.debug(s);
    MapTest.reset();
    return ok;
}

(:test)
function weiteKarteNieMitLuecken(logger as Test.Logger) as Boolean {
    MapTest.reset();
    var f = MapTest.field(null);
    f.mZoom = 1000;
    var a = MapTest.walk(f, 12, 0, 1.5);  // keine Kacheln
    MapTest.tiles("-");
    var b = MapTest.walk(f, 25, 0, 1.5);  // Kacheln ohne Höhendaten
    MapTest.reset();
    MapTest.tiles("S");
    Tiles.forget(Tiles.index(), Tiles.index()[3] as String); // Nachbarkachel im Norden fehlt
    var c = MapTest.walk(f, 25, 0, 1.5);
    logger.debug("ohne " + a + ", leer " + b + ", eine fehlt " + c);
    MapTest.reset();
    return a == 0 && b == 0 && c == 0;
}

(:test)
function ohneEmpfangWeiteKarteAlsErsatz(logger as Test.Logger) as Boolean {
    MapTest.reset();
    MapTest.tiles("S");
    var f = MapTest.field(null); // kein feines Raster, gewünscht sind 200 m
    var r = MapTest.walk(f, 12, 0, 1.5);
    logger.debug("gezeigt " + r + " Warnung " + f.warning(r));
    MapTest.reset();
    return r == 500;
}
