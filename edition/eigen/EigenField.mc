import Toybox.Activity;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Eigenbau: nur die Karte, als Zahl nur die Neigung an der eigenen Position, Zoom per Tipp, keine Töne, keine Vibration und
// keine Vollbild-Hinweise. Laden, Bericht und Stufe kommen unverändert aus SkimateField.
class EigenField extends SkimateField {

    const SOURCE_S = 6;     // so lange stehen die Quellen unten: nach dem Start-Hinweis und wenn sich eine ändert
    const LEAD_M = 30;
    const FLAT_DEG = 5;     // darunter keine Exposition
    const AHEAD_S = 5;      // so lange gehen, dann rückt der Pfeil nach unten; reichen die Daten nicht, erst 10 s später wieder
    const REFETCH_M = 60.0; // feines Raster früher holen als sonst (90 m), damit die Karte im Gehen nicht aussetzt

    var mZoom as Number = 200;         // gewünschter Kartenradius
    var mZoomTick as Number = -1000;
    var mHere as Array? = null;        // Position, nur solange es eine gibt (mLL behält die letzte)
    var mFix as Boolean = false;       // Position gilt jetzt
    var mFeinMap as Boolean = false;   // gezeigte Karte: Laserdaten (true) oder Server
    var mHead as Float? = null;        // geglättete Blickrichtung
    var mTurns as Number = 0;          // so oft hintereinander lag die Messung weit daneben (Kehre)
    var mSource as String = "";        // zuletzt gezeigte Quellen
    var mSourceTick as Number = -1000;
    var mAhead as Boolean = false;     // Pfeil unten, mehr Sicht nach vorn
    var mAheadOff as Number = -1000;
    var mTrack as Boolean = true;      // Einstellung: eigene Spur
    var mLines as Boolean = true;      // Einstellung: Höhenlinien
    var mLinesWait as Number = 0;
    var mNote as String = "";          // kurzer Hinweis im Kopf der Karte
    var mNoteTick as Number = -1000;

    function initialize() {
        SkimateField.initialize();
        mNoticeShown = true; // kein Vollbild über Garmins Hinweise; der Start-Hinweis steht im Feld
    }

    function loadSettings() as Void {
        SkimateField.loadSettings();
        var z = Application.Properties.getValue("zoomStart");
        if (z instanceof Number && EigenMap.ZOOMS.indexOf(z) >= 0) { mZoom = z; }
        var l = Application.Properties.getValue("linesOn");
        if (l instanceof Boolean) { mLines = l; }
        var t = Application.Properties.getValue("trackOn");
        if (t instanceof Boolean) { mTrack = t; }
    }

    function zoomNext() as Void {
        mZoom = EigenMap.next(mZoom);
        mZoomTick = mTick;
    }

    function compute(info as Activity.Info) as Void {
        mFix = DEBUG_POS || (info has :currentLocation && info.currentLocation != null);
        if (info.currentLocation != null) { // Kacheln der Position hier laden: weiter unten reicht der Stapelspeicher der Uhr knapp
            var at = (info.currentLocation as Position.Location).toDegrees();
            if (Fein.here(at[0], at[1]) != null) { Linien.aspect(at[0], at[1]); }
        }
        SkimateField.compute(info);
        mHere = mFix ? mLL : null;
        if (mHere == null) { return; }
        var hd = mHeading as Float?;
        var h = Sicht.smooth(mHead, hd, mTurns);
        mTurns = (mHead != null && hd != null && Sicht.diff(mHead as Float, hd as Float).abs() > 1.05) ? mTurns + 1 : 0;
        mHead = h;
        look();
        if (mTrack && info.timerState == Activity.TIMER_STATE_ON && info.currentLocationAccuracy != null
                && (info.currentLocationAccuracy as Number) >= Position.QUALITY_USABLE) {
            Spur.add((mHere as Array)[0] as Double, (mHere as Array)[1] as Double);
        }
        var ll = mHere as Array;
        // Je Sekunde nur eines von beiden, sonst greift die Schutzabschaltung (240.000 Rechenschritte je Aufruf).
        var to = lead(ll);
        var free = !Fein.wants(mZoom, to[0] as Double, to[1] as Double);
        if (mLines && fein() && (free || mLinesWait >= 4) && Linien.wants(mZoom, ll[0] as Double, ll[1] as Double, free ? 40 : 90)) {
            mLinesWait = 0;
            Linien.step(mZoom, ll[0] as Double, ll[1] as Double);
        } else if (Fein.here(ll[0] as Double, ll[1] as Double) == null) { // hier gibt es keine Laserdaten
            Fein.stop();
        } else {
            mLinesWait += 1;
            Fein.step(mZoom, to[0] as Double, to[1] as Double);
        }
        if (!Fein.busy() && !fein()) { EigenMap.step(mGrid, mZoom, ll[0] as Double, ll[1] as Double); }
        if (mGrid != null && !mFetching && !mTerrFetching && !mTerrFailed && mTick - mTerrLastTry >= TERRAIN_MIN_GAP_S
                && Terrain.distance(mGrid as Array, ll[0] as Double, ll[1] as Double) > REFETCH_M) {
            fetchTerrain(ll);
        }
    }

    function onTimerReset() as Void { // Aktivität gespeichert oder verworfen
        SkimateField.onTimerReset();
        Spur.clear();
    }

    // Mitte des nächsten Fensters: im Gehen etwas voraus, sonst ist es in schneller Abfahrt beim Fertigwerden schon überholt.
    function lead(ll as Array) as Array {
        if (!mAhead || mHead == null) { return ll; }
        return [(ll[0] as Double) + LEAD_M * Math.cos(mHead as Float) / FeinDaten.KY, (ll[1] as Double) + LEAD_M * Math.sin(mHead as Float) / FeinDaten.KX];
    }

    // Pfeil unten oder in der Mitte? Erst nach ein paar Sekunden wechseln, sonst springt das Bild.
    function look() as Void {
        if (mStill >= MAP_STILL_S || mHead == null) {
            mAhead = false;
        } else if (mMove >= AHEAD_S && mTick - mAheadOff >= 10) {
            mAhead = true;
        }
    }

    // Mehr Sicht nach vorn nur mit Laserdaten bis zum Rand des verschobenen Bilds, sonst bleibt die Position in der Mitte.
    function ahead(range as Number) as Boolean {
        if (!mAhead || !mFeinMap || mHead == null) { return false; }
        var m = Sicht.shiftM(range);
        var ll = mHere as Array;
        if (Fein.readyAhead(range, ll[0] as Double, ll[1] as Double, (Math.sin(mHead as Float) * m).toFloat(), (Math.cos(mHead as Float) * m).toFloat())) { return true; }
        if (range == mZoom && !Fein.busy()) {
            mAhead = false;
            mAheadOff = mTick;
        }
        return false;
    }

    // Zeigt die Karte gerade die Laserdaten aus der App?
    function fein() as Boolean {
        return mHere != null && Fein.ready(mZoom, (mHere as Array)[0] as Double, (mHere as Array)[1] as Double);
    }

    // Neigung hier aus den Laserdaten, wo es sie gibt. Nichts in Laufrichtung: Überall, wo sonst der Wert voraus steht, steht hier der an der Position.
    function slopeHints() as Void {
        if (mFix && mLL != null && !mDemo && DEBUG_CASE == 0) {
            var s = Fein.here((mLL as Array)[0] as Double, (mLL as Array)[1] as Double);
            if (s != null) {
                mSlopeHere = s;
                var a = Linien.aspect((mLL as Array)[0] as Double, (mLL as Array)[1] as Double);
                if (a != null) { mAspect = a; }
            }
        }
        if (mSlopeHere != null && mSlopeHere < FLAT_DEG) { mAspect = -1; } // fast eben: Richtung ohne Aussage
        mSlopeAhead = mSlopeHere;
        SkimateField.slopeHints();
    }

    // Garmins Hinweise werden nicht benutzt, also auch nicht geprüft.
    function checkAlerts(info as Activity.Info) as Void {
    }

    // Statt Vollbild, Ton und Vibration: ein kurzes Wort im Kopf der Karte. Der Hang voraus entfällt ganz, den Bericht zeigt
    // die Karte ohnehin.
    function pushAlert(view as FieldAlert) as Void {
        if (view instanceof WetAlert) {
            note("NASSSCHNEE");
        } else if (view instanceof SlopeAlert && (view as SlopeAlert).isAbove()) {
            note("OBEN STEIL");
        }
    }

    function note(s as String) as Void {
        mNote = s;
        mNoteTick = mTick;
    }

    // Gezeigter Kartenradius, 0 = keine Karte.
    function shownRange() as Number {
        if (mHere == null) { return 0; }
        mFeinMap = fein();
        if (mFeinMap) { return mZoom; }
        var ll = mHere as Array;
        var r = EigenMap.pick(mZoom, ll[0] as Double, ll[1] as Double);
        if (r == mZoom) { return r; }
        for (var k = EigenMap.ZOOMS.size() - 1; k >= 0; k--) { // bis die neue Stufe fertig ist, bleibt die bisherige stehen
            var z = EigenMap.ZOOMS[k] as Number;
            if (Fein.ready(z, ll[0] as Double, ll[1] as Double)) {
                mFeinMap = true;
                return z;
            }
        }
        return r;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        if (mDebugScreen != 0 && mDebugScreen != 5) { // Testansichten wie in den anderen Ausgaben
            SkimateField.onUpdate(dc);
            return;
        }
        var fg = Graphics.COLOR_WHITE;
        dc.setColor(fg, Graphics.COLOR_BLACK);
        dc.clear();
        var s = System.getDeviceSettings();
        if (dc.getWidth() < s.screenWidth * 9 / 10 || dc.getHeight() < s.screenHeight * 6 / 10) {
            screenMarker("main-small");
            drawSmall(dc, fg);
            return;
        }
        if (mDebugScreen == 0) {
            if (mNoticeFieldTick < 0) { mNoticeFieldTick = mTick; }
            if (noticeOn()) {
                screenMarker("notice-field");
                NoticeAlert.drawAlert(dc);
                return;
            }
        }
        var range = shownRange();
        Draw.checkBegin();
        if (range > 0) {
            screenMarker("map" + range);
            drawMap(dc, range, fg);
        } else {
            screenMarker("no-map");
            drawNoMap(dc, fg);
        }
        if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd(range > 0 ? "map" + range : "no-map"); }
    }

    // Karte bis zum Rand: Grund schwarz = flach, grau = Auslauf unter einem Steilhang.
    function drawMap(dc as Graphics.Dc, range as Number, fg as Number) as Void {
        Draw.gLight = false;
        Sicht.set(dc, range, mHead, ahead(range));
        var any = mFeinMap ? Fein.draw(dc, mHere as Array) : EigenMap.draw(dc, range, mHere as Array, mHead);
        if (mFeinMap && mLines && Linien.ready(range)) { Linien.draw(dc, mHere as Array); }
        if (mTrack) { Spur.draw(dc, mHere as Array); }
        Sicht.overlay(dc, mHead, !any);
        drawTop(dc, warning(range), fg);
        drawSource(dc, range, fg);
    }

    // Nennt der Bericht bei einem Lawinenproblem diese Exposition und Höhe? Rund um die Höhengrenze lieber ja, wie bei der Stufe.
    // Nein heißt nur „nicht genannt“, nie „unkritisch“.
    function named(alt as Number) as Boolean {
        if (mBulletin == null || mAspect < 0) { return false; }
        var ps = (mBulletin as Dictionary)["p"];
        if (!(ps instanceof Array)) { return false; }
        for (var i = 0; i < ps.size(); i++) {
            var p = ps[i] as Dictionary;
            if ("xx".equals(p["t"]) || ((p["a"] as Number) & (1 << mAspect)) == 0) { continue; } // xx: Dienst nennt kein Problem
            var lb = Bulletin.boundM(p["lb"], mTreeline);
            var ub = Bulletin.boundM(p["ub"], mTreeline);
            if ((lb == null || alt >= lb - Bulletin.near(p["lb"])) && (ub == null || alt < ub + Bulletin.near(p["ub"]))) { return true; }
        }
        return false;
    }

    // Kopf: Neigung und Exposition hier, Gefahrenstufe, nur bei Bedarf eine Warnung (dann ohne Exposition: Platz).
    // Farbige Exposition = im Bericht genannt. Ohne Bericht ausschreiben: ein Strich allein wirkt wie „keine Gefahr“.
    function drawTop(dc as Graphics.Dc, warn as String?, fg as Number) as Void {
        var h = dc.getHeight();
        var y = h * 15 / 100;
        var tile = h * 85 / 1000;
        var gap = tile / 3;
        var font = Horizon.font(Horizon.F_NAME);
        var bold = Horizon.font(Horizon.F_BOLD);
        var small = Horizon.font(Horizon.F_LABEL);
        var txt = mSlopeHere == null ? "--" : (mSlopeHere as Number).format("%d") + "°";
        var asp = (warn != null || mAspect < 0 || mAspect > 7) ? "" : ["N", "NO", "O", "SO", "S", "SW", "W", "NW"][mAspect] as String;
        var chip = asp.length() > 0 && (named(mAlt) || (altOff() && named(mAlt - mAltErr)));
        var name = warn != null ? warn as String : (mBulletin == null ? "Kein Bericht" : "");
        var level = mBulletin != null || asp.length() == 0;
        var tw = dc.getTextWidthInPixels(txt, font);
        var aw = asp.length() == 0 ? 0 : gap + dc.getTextWidthInPixels(asp, bold) + (chip ? gap : 0);
        var tot = tw + aw + (level ? gap + tile : 0) + (name.length() > 0 ? gap * 2 / 3 + dc.getTextWidthInPixels(name, small) : 0);
        var ph = dc.getFontHeight(font) * 95 / 100;
        var x = (dc.getWidth() - tot) / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x - ph / 3, y - ph / 2, tot + ph * 2 / 3, ph, ph / 2);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "wert", x, y, font, txt, Graphics.TEXT_JUSTIFY_LEFT);
        x += tw;
        if (aw > 0) {
            if (chip) {
                dc.setColor(Draw.levelColor(mLevel), Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(x + gap, y - tile / 2, aw - gap, tile, tile / 6);
                dc.setColor(mLevel == 5 ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            }
            Draw.text(dc, "expo", x + gap + (chip ? gap / 2 : 0), y, bold, asp, Graphics.TEXT_JUSTIFY_LEFT);
            x += aw;
        }
        if (level) {
            Draw.levelTile(dc, x + gap, y - tile / 2, tile, mLevel, Horizon.font(Horizon.F_WORD));
            x += gap + tile;
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "hinweis", x + gap * 2 / 3, y, small, name, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Neues steht FIELD_ALERT_S lang im Kopf, Dauerndes im Wechsel mit der Stufe (je 3 s).
    function warning(range as Number) as String? {
        if (mTick - mNoteTick < FIELD_ALERT_S) { return mNote; }
        var on = mTick % 6 < 3;
        if (range != mZoom && (on || mTick - mZoomTick < 3)) { return "LÄDT " + mZoom + " m"; }
        if (!on) { return null; }
        if (altOff() && mBulletin != null) { return "HÖHE PRÜFEN"; }
        if (!mFeinMap && mTick % 30 < 3) { return "GROBE KARTE"; } // größere Felder, ab 500 m ohne Auslauf: immer wieder sagen
        return mBulletin == null && mStatus.equals("Bericht abgelaufen") ? "ABGELAUFEN" : null;
    }

    // Quellen von Bericht und Höhendaten: nur kurz am unteren Rand, nach dem Start und wenn sich etwas ändert.
    function drawSource(dc as Graphics.Dc, range as Number, fg as Number) as Void {
        var a = mBulletin == null ? "" : (mBulletin as Dictionary)["src"] as String;
        var b = mFeinMap ? "Höhen: BEV" : (range <= EigenMap.FINE_MAX ? "Höhen: Copernicus" : "Auslauf unbekannt");
        if (!mSource.equals(a + b)) {
            mSource = a + b;
            mSourceTick = mTick;
        }
        if (mTick - mSourceTick >= SOURCE_S) { return; }
        var h = dc.getHeight();
        var font = Horizon.font(Horizon.F_LABEL);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, h * 81 / 100, h, h);
        Horizon.line1(dc, "quelle", 0.85, a.length() > 0 ? ["Bericht: " + a, a] : [mStatus, ""], fg, font);
        Horizon.line1(dc, "hoehen", 0.92, [b], Horizon.grey(4, fg), font);
    }

    // Keine Karte: sagen, warum, nie eine leere Fläche zeigen. Unten der Bericht wie gewohnt.
    function drawNoMap(dc as Graphics.Dc, fg as Number) as Void {
        Draw.gLight = false;
        var why = "Warte auf GPS";
        if (mHere != null) {
            why = (Fein.busy() || mTerrFetching || mTileFetching || SlopeMap.gGrid != EigenMap.gFineGrid || EigenMap.gNewGrid != null) ? "Karte lädt …" : "Keine Karte";
        }
        if (mHere != null) {
            Horizon.row(dc, "status", 0.2, [mBulletin == null ? mStatus : (mBulletin as Dictionary)["name"] as String, statusShort()], Horizon.grey(3, fg));
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "karte", dc.getWidth() / 2, dc.getHeight() * 33 / 100, Horizon.font(Horizon.F_NAME), why, Graphics.TEXT_JUSTIFY_CENTER);
        if (mSlopeHere != null) {
            Horizon.row(dc, "hier", 0.45, ["Neigung hier " + (mSlopeHere as Number).format("%d") + "°"], fg);
        }
        Horizon.line(dc, fg);
        drawReport(dc, fg);
    }
}
