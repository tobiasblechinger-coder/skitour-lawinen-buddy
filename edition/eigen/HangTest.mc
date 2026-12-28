import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Test;

// Prüfungen für den Eigenbau, nur in Test-Builds enthalten (monkeyc -t, siehe tools/eigen_sim.sh).
(:test)
module HangTest {

    const LAT = 46.87d; // außerhalb der Laserdaten
    const LON = 11.03d;

    // Raster 25 x 25 zu 25 m, überall dieselbe Neigung.
    function grid(deg as Number) as Array {
        var b = new [25 * 25 * 3]b;
        for (var k = 0; k < 25 * 25; k++) {
            b[k * 3] = deg + 48;
            b[k * 3 + 1] = 48;
            b[k * 3 + 2] = 48;
        }
        return [LAT, LON, 25, 25, b, 3];
    }

    // Feld ohne Netz und ohne gespeicherte Kacheln: Die Anfrage gilt als unterwegs, dann startet compute() keine weitere.
    function field(g as Array?) as EigenField {
        var have = Tiles.index();
        while (have.size() > 0) { Tiles.forget(have, have[0] as String); }
        Tiles.gTile = null;
        Tiles.gKey = "";
        var f = new EigenField();
        f.mFetching = true;
        f.mLastTry = 0;
        f.mGrid = g;
        return f;
    }

    function walk(f as EigenField, n as Number, lat as Double, lon as Double) as Void {
        var info = new Activity.Info();
        info.currentLocation = new Position.Location({ :latitude => lat, :longitude => lon, :format => :degrees });
        info.currentSpeed = 1.0;
        info.currentHeading = 0.0;
        for (var k = 0; k < n; k++) { f.compute(info); }
    }
}

// Erwartete Werte aus tools/eigen_gelaende.py, mit Python nachgerechnet.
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
function feinExposition(logger as Test.Logger) as Boolean {
    var soll = [[47.337619d, 11.010977d, 3], [47.373963d, 11.19483d, 5], [47.358279d, 11.013156d, 7], [47.367078d, 11.089484d, 1],
        [47.413332d, 11.178532d, 5], [47.380949d, 11.061987d, 2], [47.374279d, 11.218064d, 4], [47.322259d, 11.08512d, 4]];
    var ok = true;
    var s = "";
    for (var k = 0; k < soll.size(); k++) {
        var a = Fein.aspect(soll[k][0] as Double, soll[k][1] as Double);
        s += a + " ";
        ok = ok && a == soll[k][2];
    }
    logger.debug(s);
    return ok && Fein.aspect(47.44d, 11.05d) == null && Fein.aspect(46.87d, 11.03d) == null;
}

// Zelle hier 20°, alles nördlich davon 40°, Blick nach Norden: angezeigt werden darf nur 20°. Ohne Laserdaten steht das dabei.
(:test)
function nurNeigungHier(logger as Test.Logger) as Boolean {
    var g = HangTest.grid(20);
    var b = g[4] as ByteArray;
    for (var k = 13 * 25; k < 25 * 25; k++) { b[k * 3] = 40 + 48; }
    var f = HangTest.field(g);
    HangTest.walk(f, 6, HangTest.LAT, HangTest.LON);
    logger.debug("hier " + f.mSlopeHere + " voraus " + f.mSlopeAhead + " fein " + f.mFein + " " + f.status());
    return f.mSlopeHere == 20 && f.mSlopeAhead == 20 && !f.mFein && f.status().equals("Grobe Geländedaten") && f.smallText().equals("~20°");
}

// Laserdaten gehen vor; ohne Position verschwindet der Wert sofort, ein alter bleibt nie stehen.
(:test)
function ohnePositionKeinWert(logger as Test.Logger) as Boolean {
    var f = HangTest.field(null);
    HangTest.walk(f, 3, 47.35d, 11.088d);
    var s = f.mSlopeHere + " " + f.mAspect + " " + f.mFein + "; ";
    var ok = f.mSlopeHere == 52 && f.mAspect >= 0 && f.mFein && f.smallText().equals("52°");
    f.compute(new Activity.Info());
    s += f.mSlopeHere + " " + f.mAspect + " " + f.mFein + " " + f.why();
    logger.debug(s);
    return ok && f.mSlopeHere == null && f.mAspect == -1 && !f.mFein && f.why().equals("Warte auf GPS") && f.smallText().equals("--");
}

// An der Grenze der Laserdaten ohne Server: kein Wert statt „flach“.
(:test)
function ohneDatenKeinWert(logger as Test.Logger) as Boolean {
    var f = HangTest.field(null);
    HangTest.walk(f, 3, 47.44d, 11.05d);
    logger.debug(f.mSlopeHere + " " + f.mAspect + " " + f.why());
    return f.mSlopeHere == null && f.mAspect == -1;
}

// Fast eben: keine Exposition, auch nicht die vom Server.
(:test)
function expositionNichtImFlachen(logger as Test.Logger) as Boolean {
    var f = HangTest.field(null);
    HangTest.walk(f, 1, 47.35d, 11.088d);
    var a = f.mAspect;
    HangTest.walk(f, 1, 47.367d, 11.165d);
    logger.debug("steil " + a + ", flach " + f.mAspect);
    return a >= 0 && f.mAspect == -1;
}

// Gezeigt werden alle Probleme, die der Bericht für Exposition und Höhe nennt, sonst keines.
(:test)
function problemeHier(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    f.mTreeline = 1900;
    f.mAltOk = true;
    f.mAltErr = 0;
    f.mBulletin = { "p" => [{ "t" => "ws", "a" => 3, "lb" => "2200" }, { "t" => "pw", "a" => 255, "lb" => "WG" }, { "t" => "gl", "a" => 16, "ub" => "2600" }, { "t" => "xx", "a" => 255 }] };
    // [Exposition, Höhe, erwartet]
    var soll = [[1, 2400, "ws pw "], [1, 2150, "ws pw "], [1, 2050, "pw "], [1, 1750, "pw "], [1, 1650, ""], [4, 2400, "pw gl "], [4, 2650, "pw gl "],
        [4, 2750, "pw "], [6, 2400, "pw "], [4, 1500, "gl "], [-1, 2400, "ws pw gl "], [-1, 1500, "gl "]];
    var ok = true;
    var s = "";
    for (var k = 0; k < soll.size(); k++) {
        f.mAspect = soll[k][0] as Number;
        f.mAlt = soll[k][1] as Number;
        var t = "";
        var p = f.problems();
        for (var i = 0; i < p.size(); i++) { t += p[i] + " "; }
        s += t + "| ";
        ok = ok && t.equals(soll[k][2] as String) && f.marked() == (p.size() > 0 && f.mAspect >= 0);
    }
    logger.debug(s);
    return ok;
}

// Höhenmesser 400 m zu tief: Probleme beider Höhen. Höhe unbekannt: alle der Exposition.
(:test)
function problemeBeiUnsichererHoehe(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    f.mAspect = 0;
    f.mAlt = 1900;
    f.mAltOk = true;
    f.mBulletin = { "p" => [{ "t" => "ws", "a" => 255, "lb" => "2200" }, { "t" => "we", "a" => 255, "ub" => "2000" }, { "t" => "ns", "a" => 16 }] };
    f.mAltErr = 0;
    var a = f.problems().size();
    f.mAltErr = -400;
    var b = f.problems().size();
    f.mAltErr = 0;
    f.mAltOk = false;
    var c = f.problems().size();
    logger.debug(a + " " + b + " " + c);
    return a == 1 && b == 2 && c == 2;
}

// Ohne Problem steht da, warum; nie etwas, das nach Entwarnung klingt.
(:test)
function ohneProblemText(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    f.mBulletin = null;
    var a = f.noProblems();
    f.mStatus = "Bericht abgelaufen";
    var b = f.noProblems();
    f.mBulletin = { "p" => [{ "t" => "ws", "a" => 1 }, { "t" => "xx", "a" => 255 }] };
    var c = f.noProblems();
    f.mBulletin = { "p" => [{ "t" => "xx", "a" => 255 }] };
    var d = f.noProblems();
    logger.debug(a + ", " + b + ", " + c + ", " + d);
    return a.equals("Kein Bericht") && b.equals("Bericht abgelaufen") && c.equals("Bericht nennt hier nichts") && d.equals("Siehe Bericht");
}

// Unterste Zeile: die Höhe, aber nur eine bekannte.
(:test)
function hoeheUnten(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    f.mSlopeHere = null;
    f.mAlt = 2410;
    f.mAltOk = true;
    var a = f.status();
    f.mAltOk = false;
    logger.debug(a + " / " + f.status());
    return a.equals("2410 m") && f.status().equals("");
}

// Farben wechseln genau an den Klassengrenzen der Garmin-Karte.
(:test)
function farbenWieAufDerKarte(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    return f.slopeColor(29) == -1 && f.slopeColor(30) == 0xF1F0A6 && f.slopeColor(34) == 0xF1F0A6 && f.slopeColor(35) == 0xEDBD86
        && f.slopeColor(39) == 0xEDBD86 && f.slopeColor(40) == 0xE2744F && f.slopeColor(44) == 0xE2744F && f.slopeColor(45) == 0xC23A33;
}

// Vollbild, Ton und Vibration hängen alle an present(); das setzt mFieldAlert.
(:test)
function keineHinweiseMitTon(logger as Test.Logger) as Boolean {
    var f = new EigenField();
    f.pushAlert(new SlopeAlert(38, 35, 3, "Steiler Hang voraus"));
    if (!f.mNote.equals("")) { return false; }
    f.pushAlert(new SlopeAlert(38, 35, 3, "Steiler Hang oberhalb"));
    var a = f.status();
    f.pushAlert(new WetAlert(4, 3));
    f.nextAlert();
    logger.debug(a + " / " + f.status());
    return f.mFieldAlert == null && f.mQueue.size() == 0 && a.equals("Steilhang oberhalb") && f.status().equals("Nassschnee im Bericht");
}

// --- Nachgeladene Kacheln (Kacheln.mc)

(:test)
module KachelTest {
    // Leerer Speicher, dann n Kacheln in einer Reihe ab [zeile, spalte], als wären sie gerade geladen worden.
    function fill(n as Number, r as Number, c as Number) as Void {
        Kacheln.clear();
        Kacheln.gAus = false;
        Kacheln.gSkip = {} as Dictionary<Number, Boolean>;
        Kacheln.gFails = 0;
        Kacheln.gWaitTill = 0;
        for (var k = 0; k < n; k++) { load(r * 1000 + c + k); }
    }

    function load(id as Number) as Void {
        Kacheln.gAsk = id;
        Kacheln.answer(200, text());
    }

    // Überall 33° Nordwest, im Block (40, 60) Prüfwerte aus tools/karte/tirol_kacheln.py: 15, 16, 17, 19.
    function text() as String {
        var b = "" + 82.toChar() + 35.toChar() + 69.toChar() + 88.toChar();
        while (b.length() < 10000) { b += b; }
        b = b.substring(0, 10000) as String;
        return (b.substring(0, 4120) as String) + 54.toChar() + 104.toChar() + 86.toChar() + 66.toChar() + (b.substring(4124, 10000) as String);
    }

    function stored(ids as Array<Number>) as Number {
        var n = 0;
        for (var k = 0; k < ids.size(); k++) { if (Application.Storage.getValue(Kacheln.key(ids[k])) != null) { n += 1; } }
        return n;
    }
}

(:test)
function kachelLesen(logger as Test.Logger) as Boolean {
    var t = Kacheln.bytes(KachelTest.text());
    var s = "";
    var p = [[0, 0], [0, 1], [1, 0], [1, 1], [40, 60], [40, 61], [41, 60], [41, 61]];
    for (var k = 0; k < p.size(); k++) {
        var v = Kacheln.decode(t, p[k][0] as Number, p[k][1] as Number) as Array<Number>;
        s += v[0] + "/" + v[1] + " ";
    }
    logger.debug(s);
    return s.equals("33/7 31/7 35/7 32/7 15/7 16/7 17/7 19/7 ");
}

// Nach dem Laden zeigt das Feld den genauen Wert, auch ohne Netz; daneben (keine Kachel) nicht.
(:test)
function kachelImFeld(logger as Test.Logger) as Boolean {
    KachelTest.fill(1, 134, 114);
    var f = HangTest.field(null);
    HangTest.walk(f, 2, 47.205388d, 11.01d);
    var a = f.mSlopeHere + " " + f.mAspect + " " + f.mFein;
    HangTest.walk(f, 2, 47.215d, 11.01d);
    var b = f.mSlopeHere + " " + f.mFein;
    Kacheln.clear();
    logger.debug(a + ", daneben " + b);
    return a.equals("35 7 true") && b.equals("null false");
}

(:test)
function kachelReihenfolge(logger as Test.Logger) as Boolean {
    KachelTest.fill(0, 0, 0);
    var a = Kacheln.next(134, 114);
    var n = Kacheln.gMissing;
    KachelTest.load(134114);
    var b = Kacheln.next(134, 114);
    Kacheln.gAsk = b;
    Kacheln.answer(404, null);          // gibt es nicht: nicht wieder fragen
    var c = Kacheln.next(134, 114);
    Kacheln.gAsk = c;
    Kacheln.gAskAt = 100;
    Kacheln.answer(-104, null);         // kein Handy: warten
    var w = Kacheln.gWaitTill;
    Kacheln.gAsk = c;
    Kacheln.answer(200, "zu kurz");
    logger.debug(a + " " + n + " " + b + " " + c + " warten bis " + w + ", " + Kacheln.gWaitTill + " vorhanden " + Kacheln.have().size());
    var ok = a == 134114 && n == 81 && b != a && c != b && w == 115 && Kacheln.gWaitTill == 130 && Kacheln.have().size() == 1;
    Kacheln.clear();
    return ok;
}

// Unterwegs fliegt raus, was weiter als 8 km weg ist.
(:test)
function kachelnUnterwegsLoeschen(logger as Test.Logger) as Boolean {
    KachelTest.fill(12, 134, 100);      // Spalten 100 bis 111
    Kacheln.trim(134, 111);             // 103 bis 111 bleiben
    var weg = KachelTest.stored([134100, 134101, 134102] as Array<Number>);
    var da = KachelTest.stored([134103, 134107, 134111] as Array<Number>);
    logger.debug("übrig " + Kacheln.have().size() + ", weg " + weg + ", da " + da);
    var ok = Kacheln.have().size() == 9 && weg == 0 && da == 3;
    Kacheln.clear();
    return ok;
}

// Aktivität gespeichert: Speicher leer, nichts wird nachgeladen, auch keine späte Antwort. Mit Einstellung „behalten“ bleibt alles.
(:test)
function kachelnNachDerTourLoeschen(logger as Test.Logger) as Boolean {
    KachelTest.fill(5, 134, 114);
    var ids = Kacheln.have().keys() as Array<Number>;
    var f = HangTest.field(null);
    f.mKeep = true;
    f.onTimerReset();
    var a = KachelTest.stored(ids);
    f.mKeep = false;
    f.onTimerReset();
    var b = KachelTest.stored(ids);
    KachelTest.load(134114);            // Antwort kam erst danach
    var c = KachelTest.stored(ids);
    var rest = "" + Application.Storage.getValue("nidx") + Application.Storage.getValue("nneu") + Application.Storage.getValue("ntag") + Tiles.index().size();
    logger.debug("behalten " + a + ", gelöscht " + b + ", später " + c + ", Rest " + rest);
    Kacheln.gAus = false;
    return a == 5 && b == 0 && c == 0 && rest.equals("nullnullnull0");
}

// Beim Start: Reste nach drei Tagen weg, abgebrochenes Löschen wird beendet, Frisches bleibt.
(:test)
function kachelnBeimStartAufraeumen(logger as Test.Logger) as Boolean {
    KachelTest.fill(2, 134, 114);
    Kacheln.start();
    var a = Kacheln.have().size();
    Application.Storage.setValue("ntag", Kacheln.today() - 3);
    Kacheln.start();
    var b = Kacheln.have().size();
    KachelTest.fill(2, 134, 114);
    Application.Storage.setValue("nweg", true);
    Kacheln.gHave = null;               // wie nach einem Neustart
    Kacheln.start();
    var c = KachelTest.stored([134114, 134115] as Array<Number>);
    logger.debug(a + " " + b + " " + c);
    return a == 2 && b == 0 && c == 0;
}
