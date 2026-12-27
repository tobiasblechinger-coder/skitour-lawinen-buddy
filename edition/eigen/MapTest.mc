import Toybox.Activity;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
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

// --- Laserdaten (Leutasch). Erwartete Werte aus tools/eigen_gelaende.py, mit Python nachgerechnet.

(:test)
module FeinTest {
    function walk(f as EigenField, n as Number, lat as Double, lon as Double) as Void {
        var info = new Activity.Info();
        info.currentLocation = new Position.Location({ :latitude => lat, :longitude => lon, :format => :degrees });
        info.currentSpeed = 1.0;
        info.currentHeading = 0.0;
        for (var k = 0; k < n; k++) { f.compute(info); }
    }

    // Alle Strecken des Linienfensters nachrechnen: [Anzahl, falsche Höhe, falsche Seite, Striche]
    function lines(lv as Number) as Array<Number> {
        var w = Linien.gWin as Array<Number>;
        var c = {} as Dictionary<String, ByteArray>;
        var r = [0, 0, 0, 0] as Array<Number>;
        for (var j = 0; j < Linien.gRows.size(); j += 3) {
            var b = Linien.gRows[j];
            for (var k = 0; k < b.size(); k += 7) {
                var i0 = w[1] - Linien.HALF[lv] + (b[k] as Number);
                var j0 = w[2] - Linien.HALF[lv] + j;
                var z = [Linien.height(c, lv, i0, j0), Linien.height(c, lv, i0 + 1, j0), Linien.height(c, lv, i0, j0 + 1), Linien.height(c, lv, i0 + 1, j0 + 1)];
                var soll = (b[k + 5] as Number) * Linien.EVERY[lv];
                var tol = 2 + ((z[1] as Number) - (z[0] as Number)).abs() / 100 + ((z[2] as Number) - (z[0] as Number)).abs() / 100 + ((z[3] as Number) - (z[1] as Number)).abs() / 100;
                r[0] += 1;
                if ((at(z, b[k + 1] as Number, b[k + 2] as Number) - soll).abs() > tol || (at(z, b[k + 3] as Number, b[k + 4] as Number) - soll).abs() > tol) { r[1] += 1; }
                // rechts der Strecke: Gefälle entlang (dy, -dx) muss negativ sein
                var dx = (b[k + 3] as Number) - (b[k + 1] as Number);
                var dy = (b[k + 4] as Number) - (b[k + 2] as Number);
                var gx = (z[1] as Number) - (z[0] as Number) + (z[3] as Number) - (z[2] as Number);
                var gy = (z[2] as Number) - (z[0] as Number) + (z[3] as Number) - (z[1] as Number);
                if (dy * gx - dx * gy > 0) { r[2] += 1; }
                if (((b[k + 6] as Number) & 2) != 0) { r[3] += 1; }
            }
        }
        return r;
    }

    function at(z as Array, x as Number, y as Number) as Float {
        var u = x / 200.0;
        var v = y / 200.0;
        return ((z[0] as Number) * (1 - u) + (z[1] as Number) * u) * (1 - v) + ((z[2] as Number) * (1 - u) + (z[3] as Number) * u) * v;
    }

    function reset() as Void {
        MapTest.reset();
        Fein.stop();
        Fein.gWin = null;
        Linien.stop();
        Linien.gWin = null;
    }
}

(:test)
function feinNeigungHier(logger as Test.Logger) as Boolean {
    var a = Fein.here(47.35d, 11.088d);     // Hohe Munde, Ostseite
    var b = Fein.here(47.367d, 11.165d);    // Weidach
    var c = Fein.here(47.3535d, 11.101d);   // Rauthhütte, im Auslauf
    var d = Fein.here(47.44d, 11.05d);      // Deutschland: keine Laserdaten
    var e = Fein.here(46.87d, 11.03d);      // außerhalb des Gebiets
    logger.debug(a + " " + b + " " + c + " " + d + " " + e);
    return a == 52 && b == 2 && c == 13 && d == null && e == null;
}

(:test)
function feinAlleZoomstufen(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var f = MapTest.field(null);
    var s = "";
    var ok = true;
    for (var z = 0; z < 4; z++) {
        f.mZoom = EigenMap.ZOOMS[z] as Number;
        var n = 0;
        var max = 0;
        do {
            var t = System.getTimer();
            FeinTest.walk(f, 1, 47.3515d, 11.0945d);
            t = System.getTimer() - t;
            if (t > max) { max = t; }
            n += 1;
        } while (!f.fein() && n < 20);
        s += f.mZoom + " m: " + n + " s, max " + max + " ms, " + System.getSystemStats().usedMemory / 1024 + " kB; ";
        ok = ok && f.fein() && f.shownRange() == f.mZoom && n <= 6;
    }
    logger.debug(s);
    return ok;
}

// Fenster und Einzelwert müssen übereinstimmen: gleiche Stelle, gleiche Farbe, nichts gespiegelt oder verschoben.
(:test)
function feinKarteStimmtMitWertUeberein(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var f = MapTest.field(null);
    FeinTest.walk(f, 8, 47.3515d, 11.0945d);
    if (!f.fein()) { return false; }
    var w = Fein.gWin as Array<Number>;
    var falsch = 0;
    var steil = 0;
    for (var j = 0; j < 71; j += 7) {
        for (var i = 0; i < 71; i += 5) {
            var code = 0;
            var r = Fein.gRuns[j];
            for (var k = 0; k < r.size(); k += 3) {
                if (i >= (r[k] as Number) && i <= (r[k + 1] as Number)) { code = r[k + 2] as Number; break; } // innere Abschnitte stehen vorn
            }
            var v = Fein.here(FeinDaten.LAT0 + ((w[2] - 35 + j) * 10 + 5) / FeinDaten.KY, FeinDaten.LON0 + ((w[1] - 35 + i) * 10 + 5) / FeinDaten.KX);
            var soll = v >= 45 ? 4 : (v >= 40 ? 3 : (v >= 35 ? 2 : (v >= 30 ? 1 : 0)));
            if (soll > 0) { steil += 1; }
            if ((code == 5 ? 0 : code) != soll) { falsch += 1; }
        }
    }
    logger.debug("falsch " + falsch + ", steil " + steil);
    return falsch == 0 && steil > 5;
}

(:test)
function feinNieMitLuecken(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var f = MapTest.field(null);
    FeinTest.walk(f, 8, 47.428d, 11.245d);  // Leutaschklamm: nächste Lücke in 461 m
    var a = f.fein();                        // 200 m geht
    f.mZoom = 500;
    FeinTest.walk(f, 8, 47.428d, 11.245d);
    var b = f.fein();                        // 500 m nicht
    f.mZoom = 200;
    FeinTest.walk(f, 8, 46.87d, 11.03d);
    var c = f.fein() || f.shownRange() != 0; // außerhalb, ohne Server: keine Karte
    logger.debug(a + " " + b + " " + c);
    return a && !b && !c;
}

// Nach dem Tipp bleibt die bisherige Karte stehen, bis die neue Stufe fertig ist.
(:test)
function feinZoomOhneLuecke(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var f = MapTest.field(null);
    FeinTest.walk(f, 8, 47.3515d, 11.0945d);
    var s = "";
    var ok = f.shownRange() == 200;
    for (var z = 0; z < 4; z++) {
        f.zoomNext();
        for (var k = 0; k < 5; k++) {
            s += f.shownRange() + " ";
            ok = ok && f.shownRange() > 0;
            FeinTest.walk(f, 1, 47.3515d, 11.0945d);
        }
        ok = ok && f.shownRange() == f.mZoom;
    }
    logger.debug(s);
    return ok;
}

// Die Karte darf nicht aussetzen, weder im Aufstieg noch bei 12 m/s in der Abfahrt.
(:test)
function feinBleibtImGehen(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var f = MapTest.field(null);
    FeinTest.walk(f, 8, 47.3515d, 11.0945d);
    var auf = 0;
    for (var k = 0; k < 150; k++) {
        FeinTest.walk(f, 1, 47.3515d + k * 1.5 / 111178.0, 11.0945d);
        if (!f.fein()) { auf += 1; }
    }
    var ab = 0;
    var mitte = 0;
    for (var k = 0; k < 60; k++) {
        FeinTest.walk(f, 1, 47.3535d + k * 12.0 / 111178.0, 11.0945d);
        if (!f.fein()) { ab += 1; }
        f.shownRange();
        if (!f.ahead(200)) { mitte += 1; }
    }
    logger.debug("Lücken: Aufstieg " + auf + " s, Abfahrt " + ab + " von 60 s, Pfeil dabei in der Mitte " + mitte + " s");
    return auf == 0 && ab == 0 && mitte <= 1;
}

// Drehung: Zittern bleibt weg, eine Drehung kommt an, eine Kehre schnell, auch über Norden hinweg.
(:test)
function drehungRuhig(logger as Test.Logger) as Boolean {
    var h = 0.0 as Float?;
    for (var k = 0; k < 20; k++) { h = Sicht.smooth(h, k % 2 == 0 ? 0.07 : -0.07, 0); }
    if (h != 0.0) { logger.debug("zittert " + h); return false; }
    var max = 0.0;
    for (var k = 0; k < 8; k++) { // 40° Drehung
        var o = h as Float;
        h = Sicht.smooth(h, 0.7, 0);
        if ((h as Float) - o > max) { max = (h as Float) - o; }
    }
    logger.debug("nach 8 s " + h + ", größter Schritt " + max);
    if (((h as Float) - 0.7).abs() > 0.09 || max > 0.45) { return false; }
    var a = Sicht.smooth(h, 3.0, 0); // Ausreißer: erste Messung zählt nicht
    var b = Sicht.smooth(h, 3.0, 1);
    var c = Sicht.smooth(3.1, -3.0, 0) as Float; // über Süden, 10°
    logger.debug(a + " " + b + " " + c);
    return a == h && b == 3.0 && (c > 3.1 || c < -3.0) && Sicht.smooth(null, 1.0, 0) == 1.0 && Sicht.smooth(1.0, null, 0) == null;
}

// Höhe und Exposition gegen Werte, die mit Python aus denselben Laserdaten gerechnet sind: [lat, lon, Exposition, Höhe].
(:test)
function hoeheUndExposition(logger as Test.Logger) as Boolean {
    var soll = [[47.337619d, 11.010977d, 3, 1779], [47.373963d, 11.19483d, 5, 1445], [47.358279d, 11.013156d, 7, 2634],
        [47.367078d, 11.089484d, 1, 1309], [47.413332d, 11.178532d, 5, 1706], [47.380949d, 11.061987d, 2, 1972],
        [47.374279d, 11.218064d, 4, 1245], [47.322259d, 11.08512d, 4, 830]];
    var ok = true;
    var s = "";
    for (var k = 0; k < soll.size(); k++) {
        var a = Linien.aspect(soll[k][0] as Double, soll[k][1] as Double);
        var i = Math.floor(Fein.xOf(soll[k][1] as Double) / 20 - 0.5).toNumber();
        var j = Math.floor(Fein.yOf(soll[k][0] as Double) / 20 - 0.5).toNumber();
        var c = {} as Dictionary<String, ByteArray>;
        var h = ((Linien.height(c, 0, i, j) as Number) + (Linien.height(c, 0, i + 1, j) as Number)
            + (Linien.height(c, 0, i, j + 1) as Number) + (Linien.height(c, 0, i + 1, j + 1) as Number)) / 4;
        s += a + "/" + h + " ";
        ok = ok && a == soll[k][2] && (h - (soll[k][3] as Number)).abs() <= 1;
    }
    logger.debug(s);
    return ok && Linien.aspect(47.44d, 11.05d) == null && Linien.aspect(46.87d, 11.03d) == null;
}

// Jede Linie liegt auf ihrer Höhe und hat rechts das tiefere Gelände, in allen drei Stufen.
(:test)
function linienStimmen(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var s = "";
    var ok = true;
    var zoom = [200, 500, 1000];
    for (var z = 0; z < 3; z++) {
        var n = 0;
        var max = 0;
        while (!Linien.ready(zoom[z]) && n < 20) {
            var t = System.getTimer();
            Linien.step(zoom[z], 47.3515d, 11.0945d);
            t = System.getTimer() - t;
            if (t > max) { max = t; }
            n += 1;
        }
        if (!Linien.ready(zoom[z])) { return false; }
        var r = FeinTest.lines(z);
        s += zoom[z] + " m: " + n + " Schritte, max " + max + " ms, " + r[0] + " Strecken, falsche Höhe " + r[1] + ", falsche Seite " + r[2] + ", Striche " + r[3] + "; ";
        ok = ok && r[0] > 100 && r[1] == 0 && r[2] == 0 && (z == 2 ? r[3] == 0 : r[3] > 10);
    }
    logger.debug(s);
    return ok;
}

// Exposition wird nur farbig, wenn der Bericht sie mit dieser Höhe bei einem Problem nennt.
(:test)
function expositionImBericht(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    f.mTreeline = 1900;
    f.mAspect = 1;
    f.mBulletin = null;
    if (f.named(2400)) { return false; }
    f.mBulletin = { "p" => [{ "t" => "ws", "a" => 3, "lb" => "2200" }, { "t" => "xx", "a" => 255 }] };
    var s = "" + f.named(2400) + f.named(2150) + f.named(2050); // 100 m Abstand zur Grenze
    f.mAspect = 4;
    s += f.named(2400);                                          // Süd: nicht genannt
    f.mAspect = -1;
    s += f.named(2400);                                          // eben oder unbekannt
    f.mAspect = 4;
    f.mBulletin = { "p" => [{ "t" => "gl", "a" => 16, "ub" => "WG" }] };
    s += "" + f.named(2050) + f.named(2150);                     // Waldgrenze: 200 m Abstand
    logger.debug(s);
    return s.equals("truetruefalsefalsefalsetruefalse");
}

// Fast eben: keine Exposition, auch nicht die vom Server.
(:test)
function expositionNichtImFlachen(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var f = MapTest.field(null);
    FeinTest.walk(f, 1, 47.35d, 11.088d);
    var a = f.mAspect;
    FeinTest.walk(f, 1, 47.367d, 11.165d);
    logger.debug("steil " + a + ", flach " + f.mAspect);
    return a >= 0 && f.mAspect == -1;
}

// Pfeil rückt beim Gehen nach unten, im Stehen zurück; ohne Daten bis zum Rand bleibt er in der Mitte.
(:test)
function sichtNachVorn(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    var f = MapTest.field(null);
    var s = "";
    var ok = true;
    for (var z = 0; z < 4; z++) {
        f.mZoom = EigenMap.ZOOMS[z] as Number;
        FeinTest.walk(f, 10, 47.3515d, 11.0945d);
        f.shownRange();
        ok = ok && f.ahead(f.mZoom);
        s += f.ahead(f.mZoom) + " ";
    }
    var info = new Activity.Info(); // stehen
    info.currentLocation = new Position.Location({ :latitude => 47.3515d, :longitude => 11.0945d, :format => :degrees });
    info.currentSpeed = 0.0;
    info.currentHeading = 0.0;
    f.compute(info);
    var kurz = f.mAhead;
    for (var k = 0; k < 5; k++) { f.compute(info); }
    s += "kurz " + kurz + ", lang " + f.mAhead;
    ok = ok && kurz && !f.mAhead;
    // Leutaschklamm, Blick nach Norden zur Grenze (Lücke in 461 m): 500 m gehen gar nicht, 200 m nur in der Mitte oder mit Daten
    f = MapTest.field(null);
    FeinTest.walk(f, 12, 47.4295d, 11.245d);
    f.shownRange();
    s += ", Grenze " + f.fein() + " " + f.ahead(200) + " " + Fein.gReach.format("%d") + " m";
    ok = ok && f.fein() && (!f.ahead(200) || Fein.gReach >= 280);
    logger.debug(s);
    return ok;
}

// Bildpunkte: Position sitzt auf gCy, voraus liegt oben, rechts ist rechts, die Bildmitte liegt voraus.
(:test)
function sichtRechnetRichtig(logger as Test.Logger) as Boolean {
    Sicht.gC = 227;
    Sicht.gRange = 200;
    Sicht.gScale = 227 / 200.0;
    Sicht.gCy = 227 + 91;
    Sicht.gCos = 0.0;  // Blick nach Osten
    Sicht.gSin = 1.0;
    var a = [Sicht.px(0.0, 0.0), Sicht.py(0.0, 0.0), Sicht.px(80.0, 0.0), Sicht.py(80.0, 0.0), Sicht.px(0.0, -80.0), Sicht.py(0.0, -80.0)];
    logger.debug(a.toString());
    return a[0] == 227 && a[1] == 318 && a[2] == 227 && a[3] == 227 && a[4] == 318 && a[5] == 318;
}

// Spur: Abstand, Lücken, Ausdünnen, Löschen.
(:test)
function spurAufzeichnen(logger as Test.Logger) as Boolean {
    Spur.clear();
    for (var k = 0; k < 100; k++) { Spur.add(47.35d + k / 111195.0d, 11.09d); } // 99 m in 1-m-Schritten
    var a = Spur.gX.size();
    Spur.add(47.36d, 11.09d); // Sprung über 1 km
    var b = Spur.gGap[a];
    var t = 0;
    var s = "";
    var fein = false;
    for (var k = 1; k < 5000; k++) { // 50 km in Kehren
        var m = System.getTimer();
        Spur.add(47.36d + k * 7 / 111195.0d, 11.09d + ((k / 40) % 2 == 0 ? k % 40 : 40 - k % 40) * 7 / 75300.0d);
        m = System.getTimer() - m;
        if (m > t) { t = m; }
        if (k == 1500) { s = "bei 15 km alle " + Spur.gThin + " m; "; fein = Spur.gThin < 100; }
    }
    var n = Spur.gX.size();
    var gaps = 0;
    var weit = 0;
    for (var k = 1; k < n; k++) {
        if (Spur.gGap[k]) { gaps += 1; continue; }
        var d = Spur.far(Spur.gX[k] - Spur.gX[k - 1], Spur.gY[k] - Spur.gY[k - 1]).toNumber();
        if (d > weit) { weit = d; }
    }
    logger.debug(s + a + " Punkte auf 100 m, nach 50 km " + n + ", größter Abstand " + weit + " m, Lücken " + gaps + ", max " + t + " ms, "
        + System.getSystemStats().usedMemory / 1024 + " kB");
    var ok = fein && a == 10 && b && n <= Spur.MAX && gaps == 1 && weit < 400;
    new EigenField().onTimerReset();
    return ok && Spur.gX.size() == 0;
}

// Aufgezeichnet wird nur bei laufender Aktivität und brauchbarem GPS.
(:test)
function spurNurInDerAktivitaet(logger as Test.Logger) as Boolean {
    FeinTest.reset();
    Spur.clear();
    var f = MapTest.field(null);
    var s = "";
    for (var c = 0; c < 4; c++) {
        f.mTrack = c < 3;
        var info = new Activity.Info();
        info.currentSpeed = 1.0;
        info.currentHeading = 0.0;
        info.timerState = c == 0 ? Activity.TIMER_STATE_PAUSED : Activity.TIMER_STATE_ON;
        info.currentLocationAccuracy = c == 1 ? Position.QUALITY_POOR : Position.QUALITY_GOOD;
        for (var k = 0; k < 5; k++) {
            info.currentLocation = new Position.Location({ :latitude => 47.35d + (c * 5 + k) * 0.0002, :longitude => 11.09d, :format => :degrees });
            f.compute(info);
        }
        s += Spur.gX.size() + " ";
    }
    logger.debug(s);
    Spur.clear();
    return s.equals("0 0 5 5 ");
}
