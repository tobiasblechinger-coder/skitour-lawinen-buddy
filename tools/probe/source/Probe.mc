import Toybox.Activity;
import Toybox.Application;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

// Messung für die Datenkacheln: Wie viel darf ein Datenfeld speichern, und nimmt die Uhr Dateien direkt von GitHub an?
class ProbeApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] { return [new Probe()]; }
}

class Probe extends WatchUi.DataField {
    const RAW = "https://raw.githubusercontent.com/tobiasblechinger-coder/skitour-lawinen-buddy/eigenbau/tools/probe/daten/";
    const CDN = "https://cdn.jsdelivr.net/gh/tobiasblechinger-coder/skitour-lawinen-buddy@eigenbau/tools/probe/daten/";
    var mTick as Number = 0;
    var mStep as Number = 0;
    var mBusy as Boolean = false;
    var mBlock as String = "";
    var mN as Number = 0;
    var mFull as Boolean = false;

    function initialize() { DataField.initialize(); }

    function compute(info as Activity.Info) as Void {
        mTick += 1;
        if (mTick == 1) {
            Application.Storage.clearValues();
            var s = "ABCDEFGHIJ";
            while (s.length() < 10000) { s += s; }
            mBlock = s.substring(0, 10000) as String;
            System.println("PROBE Arbeitsspeicher " + System.getSystemStats().usedMemory + " von " + System.getSystemStats().totalMemory);
            try {
                Application.Storage.setValue("b", [1, 2, 200]b as Application.PropertyValueType);
                System.println("PROBE ByteArray speicherbar: " + (Application.Storage.getValue("b") instanceof ByteArray));
            } catch (e) { System.println("PROBE ByteArray nein: " + e.getErrorMessage()); }
            return;
        }
        if (!mFull) {
            for (var k = 0; k < 10 && !mFull; k++) {
                try {
                    Application.Storage.setValue("s" + mN, mBlock);
                    mN += 1;
                } catch (e) {
                    mFull = true;
                    System.println("PROBE Speicher voll nach " + mN + " Blöcken zu 10 kB: " + e.getErrorMessage());
                }
            }
            if (mN % 100 == 0) { System.println("PROBE bisher " + mN * 10 + " kB"); }
            if (mN >= 1500) { mFull = true; System.println("PROBE keine Grenze bis 15 MB"); }
            if (mFull) {
                var ok = 0;
                for (var k = 0; k < mN; k += 50) { if (mBlock.equals(Application.Storage.getValue("s" + k))) { ok += 1; } }
                System.println("PROBE Stichproben lesbar " + ok);
                Application.Storage.clearValues();
            }
            return;
        }
        if (!mBusy && mStep < 6) {
            mBusy = true;
            var u = [RAW + "p10.txt", RAW + "p30.txt", RAW + "p60.txt", RAW + "p10.json", CDN + "p10.json", RAW + "gibtsnicht.txt"][mStep] as String;
            var json = mStep == 3 || mStep == 4;
            Communications.makeWebRequest(u, null, { :method => Communications.HTTP_REQUEST_METHOD_GET,
                :responseType => json ? Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON : Communications.HTTP_RESPONSE_CONTENT_TYPE_TEXT_PLAIN }, method(:onData));
        }
    }

    function onData(code as Number, data as Dictionary or String or Null) as Void {
        var n = data instanceof String ? (data as String).length() : (data instanceof Dictionary && (data as Dictionary)["g"] != null ? ((data as Dictionary)["g"] as String).length() : -1);
        System.println("PROBE Abruf " + mStep + " code=" + code + " Zeichen=" + n);
        if (code == 200 && data instanceof String) {
            var x = 0;
            var c = (data as String).toUtf8Array();
            for (var k = 0; k < c.size() && k < 5000; k++) { x = (x * 31 + (c[k] as Number)) % 1000003; }
            System.println("PROBE Prüfsumme " + x);
        }
        mStep += 1;
        mBusy = false;
        if (mStep == 6) { System.println("PROBE FERTIG"); }
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
    }
}
