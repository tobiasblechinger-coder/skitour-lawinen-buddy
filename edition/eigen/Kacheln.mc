import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.Time;

// Laserdaten für ganz Tirol, übers Handy nachgeladen: Kacheln von 1 x 1 km um die Position (Format: tools/karte/tirol_kacheln.py).
// Auf der Uhr liegt nur die Umgebung der laufenden Tour: Ferne Kacheln fliegen unterwegs raus, nach dem Speichern oder Verwerfen
// der Aktivität alle (oder, wenn so eingestellt, nach drei Tagen).
module Kacheln {

    const URL = "https://raw.githubusercontent.com/tobiasblechinger-coder/skitour-lawinen-buddy/kacheln/";
    const DLA = 111180.0d;   // Felder zu 10 m: 10 / DLA Grad Breite, 10 / DLO Grad Länge, ab LA, LO
    const DLO = 75500.0d;
    const LA = 46.0d;
    const LO = 9.5d;
    const RADIUS = 5;        // so weit voraus laden, in Kacheln (km)
    const WEIT = 8;          // weiter weg: unterwegs löschen
    const MAX = 220;         // nie mehr als rund 2 MB
    const TAGE = 3;
    const VERLOREN_S = 60;
    const STEIL = [45, 47, 49, 52, 55, 59, 64] as Array<Number>;

    var gHave as Dictionary<Number, Boolean>? = null; // gespeicherte Kacheln: zeile * 1000 + spalte
    var gSkip as Dictionary<Number, Boolean> = {} as Dictionary<Number, Boolean>; // gibt es nicht (außerhalb des Gebiets)
    var gId as Number = -1;           // Kachel im Arbeitsspeicher
    var gTile as ByteArray? = null;
    var gAsk as Number = -1;          // laufende Anfrage
    var gAskAt as Number = 0;
    var gWaitTill as Number = 0;
    var gFails as Number = 0;
    var gMissing as Number = -1;      // so viele fehlen noch im Umkreis, -1 = noch nicht gezählt
    var gAround as Number = 0;        // so viele gibt es dort
    var gAus as Boolean = false;      // Tour beendet: nichts mehr laden, bis die nächste läuft
    var gCount as Number = 0;         // erfolgreich geladen seit dem Start

    function row(lat as Double) as Number { return Math.floor((lat - LA) * DLA / 10).toNumber(); }
    function col(lon as Double) as Number { return Math.floor((lon - LO) * DLO / 10).toNumber(); }
    function key(id as Number) as String { return "n" + id; }

    function have() as Dictionary<Number, Boolean> {
        if (gHave == null) {
            gHave = {} as Dictionary<Number, Boolean>;
            var l = Application.Storage.getValue("nidx");
            if (l instanceof Array) {
                for (var k = 0; k < l.size(); k++) { (gHave as Dictionary<Number, Boolean>)[l[k] as Number] = true; }
            }
        }
        return gHave as Dictionary<Number, Boolean>;
    }

    // Erst die Liste, dann der Inhalt (beim Löschen) bzw. umgekehrt (beim Speichern): Bricht es dazwischen ab, bleibt höchstens eine
    // Kachel übrig, die beim nächsten Laden überschrieben wird; clear() räumt über „nneu“ auch sie weg.
    function saveIndex() as Void {
        Application.Storage.setValue("nidx", have().keys() as Array<Application.PropertyValueType>);
    }

    // --- Lesen

    // [Neigung, Exposition] im Feld der Position, null ohne Daten.
    function here(lat as Double, lon as Double) as Array<Number>? {
        var r = row(lat);
        var c = col(lon);
        if (r < 0 || c < 0) { return null; }
        var id = r / 100 * 1000 + c / 100;
        if (id != gId) {
            gTile = null;
            gId = -1;
            if (have()[id] == null) { return null; }
            var s = Application.Storage.getValue(key(id));
            if (!(s instanceof String) || (s as String).length() != 10000) {
                have().remove(id); // unvollständig: neu laden
                return null;
            }
            gTile = bytes(s as String);
            gId = id;
        }
        return decode(gTile as ByteArray, r % 100, c % 100);
    }

    function bytes(s as String) as ByteArray {
        return StringUtil.convertEncodedString(s, { :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY }) as ByteArray;
    }

    function decode(t as ByteArray, r as Number, c as Number) as Array<Number>? {
        var k = 4 * (r / 2 * 50 + c / 2);
        var v = 0;
        for (var i = 3; i >= 0; i--) {
            var z = t[k + i] as Number;
            v = v * 90 + z - (z > 92 ? 36 : 35);
        }
        var e = v % 8;
        v /= 8;
        for (var i = r % 2 * 2 + c % 2; i > 0; i--) { v /= 53; }
        v %= 53;
        return v == 52 ? null : [v < 45 ? v : STEIL[v - 45], e] as Array<Number>;
    }

    // --- Laden

    // Liegt die Kachel ganz in dem Gebiet, das fest in der App steckt (Fein)?
    function fest(r as Number, c as Number) as Boolean {
        var y = Fein.yOf(LA + r * 1000 / DLA);
        var x = Fein.xOf(LO + c * 1000 / DLO);
        return y >= 0 && x >= 0 && y + 1010 <= FeinDaten.NY * 1000 && x + 1010 <= FeinDaten.NX * 1000;
    }

    // Nächste fehlende Kachel im Umkreis, die nächstgelegene zuerst; -1 = alles da. Zählt nebenbei, wie viel fehlt.
    function next(r as Number, c as Number) as Number {
        var h = have();
        var best = -1;
        var min = 1000;
        gMissing = 0;
        gAround = 0;
        for (var j = -RADIUS; j <= RADIUS; j++) {
            for (var i = -RADIUS; i <= RADIUS; i++) {
                var d = i * i + j * j;
                if (d > RADIUS * RADIUS || r + j < 0 || c + i < 0) { continue; }
                var id = (r + j) * 1000 + c + i;
                if (gSkip[id] != null || fest(r + j, c + i)) { continue; }
                gAround += 1;
                if (h[id] != null) { continue; }
                gMissing += 1;
                if (d < min) {
                    min = d;
                    best = id;
                }
            }
        }
        return best;
    }

    // Einmal je Sekunde, solange eine Position da ist. tick = Sekunden seit dem Start.
    function step(tick as Number, lat as Double, lon as Double) as Void {
        if (gAus) { return; }
        if (gAsk >= 0) {
            if (tick - gAskAt < VERLOREN_S) { return; }
            failed(tick, 0);
        }
        if (tick < gWaitTill) { return; }
        var r = row(lat) / 100;
        var c = col(lon) / 100;
        var id = next(r, c);
        if (id < 0) {
            gWaitTill = tick + 5; // alles da: gleich wieder nachsehen
            return;
        }
        trim(r, c);
        gAsk = id;
        gAskAt = tick;
        request(id);
    }

    function request(id as Number) as Void {
        try {
            Communications.makeWebRequest(URL + id / 1000 + "/" + id % 1000 + ".txt", null, { :method => Communications.HTTP_REQUEST_METHOD_GET,
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN }, new Lang.Method(Kacheln, :onTile));
        } catch (e) {
            System.println("KACHEL Anfrage " + e.getErrorMessage());
        }
    }

    function onTile(code as Number, data as Dictionary or String or Null) as Void {
        answer(code, data);
    }

    function answer(code as Number, data) as Void {
        var id = gAsk;
        if (id < 0 || gAus) { // Tour beendet, während die Antwort unterwegs war: nichts mehr speichern
            gAsk = -1;
            return;
        }
        if (code == 404) { // hier gibt es keine Laserdaten
            gSkip[id] = true;
            gAsk = -1;
            gFails = 0;
            return;
        }
        if (code != 200 || !(data instanceof String) || (data as String).length() != 10000) {
            failed(gAskAt, code);
            return;
        }
        try {
            Application.Storage.setValue("nneu", id);
            Application.Storage.setValue(key(id), data as String);
            have()[id] = true;
            saveIndex();
            Application.Storage.setValue("ntag", today());
            gCount += 1;
            gFails = 0;
            gAsk = -1;
        } catch (e) { // Speicher voll
            System.println("KACHEL nicht gespeichert " + e.getErrorMessage());
            have().remove(id);
            failed(gAskAt, -1);
        }
    }

    // Erst schnell, dann seltener wieder versuchen: 15, 30, 60, 120 s; bremst der Server, gleich 120 s.
    function failed(tick as Number, code as Number) as Void {
        System.println("KACHEL code=" + code);
        gAsk = -1;
        gFails = (code == 429 || code == 403) ? 4 : (gFails < 4 ? gFails + 1 : 4);
        gWaitTill = tick + (15 << (gFails - 1));
    }

    // --- Löschen

    // Unterwegs: was weiter als WEIT weg ist, und bei zu vielen die entfernteste.
    function trim(r as Number, c as Number) as Void {
        var h = have();
        var ids = h.keys();
        var weg = [] as Array<Number>;
        var far = -1;
        var max = -1;
        for (var k = 0; k < ids.size(); k++) {
            var id = ids[k] as Number;
            var d = (id / 1000 - r) * (id / 1000 - r) + (id % 1000 - c) * (id % 1000 - c);
            if (d > WEIT * WEIT && weg.size() < 20) {
                weg.add(id);
            } else if (d > max) {
                max = d;
                far = id;
            }
        }
        if (weg.size() == 0 && ids.size() >= MAX && far >= 0) { weg.add(far); }
        if (weg.size() == 0) { return; }
        for (var k = 0; k < weg.size(); k++) { h.remove(weg[k]); }
        saveIndex();
        for (var k = 0; k < weg.size(); k++) { Application.Storage.deleteValue(key(weg[k])); }
    }

    // Alles weg. Der Vermerk „nweg“ steht bis zum Schluss: Wird die App mittendrin beendet, räumt der nächste Start fertig auf.
    function clear() as Void {
        Application.Storage.setValue("nweg", true);
        var ids = have().keys();
        for (var k = 0; k < ids.size(); k++) { Application.Storage.deleteValue(key(ids[k] as Number)); }
        var n = Application.Storage.getValue("nneu");
        if (n instanceof Number) { Application.Storage.deleteValue(key(n)); }
        gHave = {} as Dictionary<Number, Boolean>;
        gTile = null;
        gId = -1;
        Application.Storage.deleteValue("nidx");
        Application.Storage.deleteValue("nneu");
        Application.Storage.deleteValue("ntag");
        Application.Storage.deleteValue("nweg");
        System.println("KACHEL gelöscht " + ids.size());
    }

    function today() as Number { return Time.now().value() / 86400; }

    // Beim Start: abgebrochenes Löschen beenden, Reste einer alten Tour wegräumen.
    function start() as Void {
        var t = Application.Storage.getValue("ntag");
        if (Application.Storage.getValue("nweg") != null || (t instanceof Number && (today() - t >= TAGE || today() < t))) { clear(); }
    }
}
