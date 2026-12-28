import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;

// Hangneigung und Exposition an der Position aus Laserdaten in der App, für ein festes Gebiet (tools/eigen_gelaende.py, dort
// auch das Format). Braucht weder Netz noch Server. Außerhalb gelten die gröberen Werte vom Server.
module Fein {

    const T = 80;      // Neigungsfelder (10 m) je Kachelseite
    const TH = 60;     // Höhenpunkte (20 m) je Kachelseite
    const STUFE_H = 5;
    const KEINE = 91;  // keine Daten

    var gKey as String = "";
    var gTile as ByteArray? = null;                  // Neigungskachel der Position
    var gNear as Dictionary<String, ByteArray> = {} as Dictionary<String, ByteArray>; // Höhenkacheln um die Position, höchstens vier

    function xOf(lon as Double) as Double { return (lon - FeinDaten.LON0) * FeinDaten.KX; }
    function yOf(lat as Double) as Double { return (lat - FeinDaten.LAT0) * FeinDaten.KY; }

    // Neigung im Feld der Position, null ohne Daten.
    function here(lat as Double, lon as Double) as Number? {
        var i = Math.floor(xOf(lon) / 10).toNumber();
        var j = Math.floor(yOf(lat) / 10).toNumber();
        if (i < 0 || j < 0) { return null; }
        var key = (j / T) + "_" + (i / T);
        if (!key.equals(gKey)) {
            gTile = null;
            gTile = bytes(0, j / T, i / T, T * T);
            gKey = key;
        }
        if (gTile == null) { return null; }
        var v = ((gTile as ByteArray)[(j % T) * T + i % T] as Number) - 35;
        return v == KEINE ? null : (v >= 61 ? v - 61 : v); // ab 61: im Auslauf eines Steilhangs
    }

    // Exposition 0..7 (N, NO, …) aus den vier Höhenpunkten um die Position (20 x 20 m), null ohne Daten, -1 eben.
    function aspect(lat as Double, lon as Double) as Number? {
        var i = Math.floor(xOf(lon) / 20 - 0.5).toNumber();
        var j = Math.floor(yOf(lat) / 20 - 0.5).toNumber();
        if (gNear.size() > 4) { gNear = {} as Dictionary<String, ByteArray>; }
        var a = height(i, j);
        var b = height(i + 1, j);
        var c = height(i, j + 1);
        var d = height(i + 1, j + 1);
        if (a == null || b == null || c == null || d == null) { return null; }
        var gx = (b - a) + (d - c);
        var gy = (c - a) + (d - b);
        if (gx == 0 && gy == 0) { return -1; }
        var az = Math.toDegrees(Math.atan2(-gx, -gy)) + 382.5;
        return (az / 45).toNumber() % 8;
    }

    function height(i as Number, j as Number) as Number? {
        if (i < 0 || j < 0) { return null; }
        var key = (j / TH) + "_" + (i / TH);
        if (gNear[key] == null) {
            var b = bytes(STUFE_H, j / TH, i / TH, 2 * TH * TH);
            if (b == null) { return null; }
            gNear[key] = b as ByteArray;
        }
        var t = gNear[key] as ByteArray;
        var k = 2 * ((j % TH) * TH + i % TH);
        var z = ((t[k] as Number) - 35) * 90 + (t[k + 1] as Number) - 35;
        return z == 0 ? null : z - 1;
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

}
