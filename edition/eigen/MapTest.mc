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
        SlopeMap.gGrid = null;
        SlopeMap.gShownGrid = null;
        SlopeMap.gShown = null;
    }

    // Feld ohne Netz: Die Anfrage gilt als unterwegs, dann startet compute() keine weitere.
    function field(g as Array) as SkimateField {
        reset();
        var f = new SkimateField();
        f.mNoticeShown = true;
        f.mFetching = true;
        f.mLastTry = 0;
        f.mGrid = g;
        return f;
    }

    // n Sekunden an derselben Stelle, north Meter von der Ausgangsposition, mit Tempo speed.
    function walk(f as SkimateField, n as Number, north as Number, speed as Float) as Boolean {
        var info = new Activity.Info();
        info.currentLocation = new Position.Location({ :latitude => lat(north), :longitude => LON, :format => :degrees });
        info.currentSpeed = speed;
        var r = false;
        for (var k = 0; k < n; k++) {
            f.compute(info);
            r = f.mapReady();
        }
        return r;
    }
}

(:test)
function einstellungenStandard(logger as Test.Logger) as Boolean {
    var f = new SkimateField();
    logger.debug("Karte " + f.mMapAlways + " Ton " + f.mToneOn + " Vibration " + f.mVibeOn + " hier " + f.mMapHere);
    return f.mMapAlways && !f.mToneOn && f.mVibeOn && !f.mMapHere;
}

(:test)
function doppelpufferHaeltAlteKarte(logger as Test.Logger) as Boolean {
    MapTest.reset();
    var a = MapTest.grid(35, 0);
    var b = MapTest.grid(20, 90);
    var na = 1;
    while (!SlopeMap.prepare(a, 30)) { na += 1; }
    var nb = 1;
    while (!SlopeMap.prepare(b, 30)) {
        nb += 1;
        if (SlopeMap.gShownGrid != a || (SlopeMap.gShown as ByteArray)[0] != 2) { return false; }
    }
    logger.debug("Aufrufe " + na + " und " + nb);
    return SlopeMap.gShownGrid == b && (SlopeMap.gShown as ByteArray)[0] == 0;
}

(:test)
function karteNurMitDatenBisZumRand(logger as Test.Logger) as Boolean {
    MapTest.reset();
    if (SlopeMap.covers(MapTest.LAT, MapTest.LON, 105.0)) { return false; } // noch keine Karte
    var a = MapTest.grid(35, 0);
    while (!SlopeMap.prepare(a, 30)) { }
    return SlopeMap.covers(MapTest.lat(100), MapTest.LON, 105.0) && !SlopeMap.covers(MapTest.lat(110), MapTest.LON, 105.0);
}

(:test)
function karteBleibtImGehen(logger as Test.Logger) as Boolean {
    var f = MapTest.field(MapTest.grid(35, 0));
    if (!MapTest.walk(f, 15, 0, 1.5)) { logger.debug("keine Karte im Gehen"); return false; }
    // Neues Raster bei 90 m: Karte darf keine Sekunde verschwinden.
    f.mGrid = MapTest.grid(35, 90);
    for (var k = 0; k < 10; k++) {
        if (!MapTest.walk(f, 1, 92 + k, 1.0)) { logger.debug("Lücke bei " + k); return false; }
    }
    return SlopeMap.gShownGrid == f.mGrid;
}

(:test)
function zahlOhneDatenBisZumRand(logger as Test.Logger) as Boolean {
    var f = MapTest.field(MapTest.grid(35, 0));
    if (!MapTest.walk(f, 15, 0, 1.5)) { return false; }
    if (MapTest.walk(f, 1, 110, 1.5)) { logger.debug("Karte trotz Lücke"); return false; }
    // Neues Raster da, aber noch nicht gerechnet, und die alte Karte reicht nicht mehr: Zahl.
    f.mGrid = MapTest.grid(35, 110);
    if (MapTest.walk(f, 1, 112, 1.5)) { logger.debug("alte Karte zu weit weg"); return false; }
    return MapTest.walk(f, 8, 112, 1.5);
}

(:test)
function ohnePositionKeineKarte(logger as Test.Logger) as Boolean {
    var f = MapTest.field(MapTest.grid(35, 0));
    if (!MapTest.walk(f, 15, 0, 1.5)) { return false; }
    f.compute(new Activity.Info());
    return !f.mapReady();
}

// Mit „Karte dauerhaft“ aus gilt das Verhalten der anderen Ausgaben: Karte im Stehen, Zahl im Gehen.
(:test)
function ohneDauerkarteWieBisher(logger as Test.Logger) as Boolean {
    var f = MapTest.field(MapTest.grid(35, 0));
    f.mMapAlways = false;
    if (MapTest.walk(f, 15, 0, 1.5)) { logger.debug("Karte im Gehen"); return false; }
    if (!MapTest.walk(f, 15, 0, 0.0)) { logger.debug("keine Karte im Stehen"); return false; }
    return !MapTest.walk(f, 3, 0, 1.5);
}
