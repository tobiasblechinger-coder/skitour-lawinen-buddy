import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

// Messung für die Fenix 5 Plus: Speichergrenze, Laden im Hintergrunddienst, Geländepaket in der App.
(:background)
class ProbeApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function getInitialView() { return [new Probe()]; }
    function getServiceDelegate() { return [new Dienst()]; }
    function onBackgroundData(data) { System.println("PROBE zurueck: " + data); }
}

(:background)
class Dienst extends System.ServiceDelegate {
    var mN as Number = 0;
    var mT as Number = 0;
    var mArt as String = "";
    function initialize() { ServiceDelegate.initialize(); }
    function onTemporalEvent() {
        mT = System.getTimer();
        var s = System.getSystemStats();
        System.println("PROBE Dienst Speicher " + s.usedMemory + " von " + s.totalMemory);
        hole();
    }
    function hole() as Void {
        Communications.makeWebRequest("https://raw.githubusercontent.com/tobiasblechinger-coder/skitour-lawinen-buddy/kacheln/134/" + (100 + mN) + ".txt", null,
            { :method => Communications.HTTP_REQUEST_METHOD_GET, :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN }, method(:da));
    }
    function da(code as Number, data as Dictionary or String or Null) as Void {
        var dt = System.getTimer() - mT;
        if (code != 200) { ende("code " + code); return; }
        try {
            Application.Storage.setValue("t" + mN, data);
            mArt = "Storage im Dienst geht";
        } catch (e) {
            ende("Storage im Dienst: " + e.getErrorMessage());
            return;
        }
        mN += 1;
        System.println("PROBE Dienst " + mN + " nach " + dt + " ms, Speicher " + System.getSystemStats().usedMemory);
        if (dt > 24000 || mN >= 40) { ende(mArt); } else { hole(); }
    }
    function ende(s as String) as Void { Background.exit(s + ", geladen " + mN + " in " + (System.getTimer() - mT) + " ms"); }
}

class Probe extends WatchUi.DataField {
    var mTick as Number = 0;
    var mN as Number = 0;
    var mBlock as String = "";
    var mFull as Boolean = false;
    function initialize() { DataField.initialize(); }

    function compute(info as Activity.Info) {
        mTick += 1;
        var s = System.getSystemStats();
        if (mTick == 1) {
            var v = System.getDeviceSettings().monkeyVersion;
            System.println("PROBE Version " + v + " Feld Speicher " + s.usedMemory + " von " + s.totalMemory);
            System.println("PROBE VectorFont " + (Graphics has :getVectorFont) + " fillPolygon ja, AntiAlias " + (Graphics.Dc has :setAntiAlias));
            for (var k = 0; k < Paket.N; k += Paket.N / 4) { lade(k); }
            lade(Paket.N - 1);
        } else if (mTick == 3) {
            Application.Storage.clearValues();
            try {
                Background.registerForTemporalEvent(Time.now());
                System.println("PROBE Dienst bestellt");
            } catch (e) { System.println("PROBE Dienst nein: " + e.getErrorMessage()); }
        } else if (mTick == 50) {
            var n = 0;
            while (n < 60 && Application.Storage.getValue("t" + n) != null) { n += 1; }
            System.println("PROBE aus dem Dienst gespeichert " + n);
            Application.Storage.clearValues();
            var b = "ABCDEFGHIJ";
            while (b.length() < 10000) { b += b; }
            mBlock = b.substring(0, 10000);
        } else if (mTick > 50 && !mFull) {
            for (var k = 0; k < 10 && !mFull; k++) {
                try {
                    Application.Storage.setValue("s" + mN, mBlock);
                    mN += 1;
                } catch (e) {
                    mFull = true;
                    System.println("PROBE Speicher voll nach " + mN + " x 10 kB: " + e.getErrorMessage());
                }
            }
            if (mN % 100 == 0) { System.println("PROBE bisher " + mN * 10 + " kB"); }
            if (mN >= 1100) { mFull = true; }
            if (mFull) { Application.Storage.clearValues(); System.println("PROBE FERTIG"); }
        }
    }

    function lade(k as Number) as Void {
        var t = System.getTimer();
        var x = StringUtil.convertEncodedString(WatchUi.loadResource(Paket.id(k)), { :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY });
        System.println("PROBE Kachel " + k + " Laenge " + x.size() + " in " + (System.getTimer() - t) + " ms, Speicher " + System.getSystemStats().usedMemory);
    }

    function onUpdate(dc) { dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK); dc.clear(); }
}
