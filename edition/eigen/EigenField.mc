import Toybox.Activity;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

// Eigenbau: nur die Karte, als Zahl nur die Neigung an der eigenen Position, Zoom per Tipp, keine Töne, keine Vibration und
// keine Vollbild-Hinweise. Laden, Bericht und Stufe kommen unverändert aus SkimateField.
class EigenField extends SkimateField {

    const REFETCH_M = 60.0; // feines Raster früher holen als sonst (90 m), damit die Karte im Gehen nicht aussetzt

    var mZoom as Number = 200;         // gewünschter Kartenradius
    var mZoomTick as Number = -1000;
    var mHere as Array? = null;        // Position, nur solange es eine gibt (mLL behält die letzte)
    var mFix as Boolean = false;       // Position gilt jetzt
    var mFeinMap as Boolean = false;   // gezeigte Karte: Laserdaten (true) oder Server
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
    }

    function zoomNext() as Void {
        mZoom = EigenMap.next(mZoom);
        mZoomTick = mTick;
    }

    function compute(info as Activity.Info) as Void {
        mFix = DEBUG_POS || (info has :currentLocation && info.currentLocation != null);
        SkimateField.compute(info);
        mHere = mFix ? mLL : null;
        if (mHere == null) { return; }
        var ll = mHere as Array;
        Fein.step(mZoom, ll[0] as Double, ll[1] as Double);
        if (!Fein.busy() && !fein()) { EigenMap.step(mGrid, mZoom, ll[0] as Double, ll[1] as Double); }
        if (mGrid != null && !mFetching && !mTerrFetching && !mTerrFailed && mTick - mTerrLastTry >= TERRAIN_MIN_GAP_S
                && Terrain.distance(mGrid as Array, ll[0] as Double, ll[1] as Double) > REFETCH_M) {
            fetchTerrain(ll);
        }
    }

    // Zeigt die Karte gerade die Laserdaten aus der App?
    function fein() as Boolean {
        return mHere != null && Fein.ready(mZoom, (mHere as Array)[0] as Double, (mHere as Array)[1] as Double);
    }

    // Neigung hier aus den Laserdaten, wo es sie gibt. Nichts in Laufrichtung: Überall, wo sonst der Wert voraus steht, steht hier der an der Position.
    function slopeHints() as Void {
        if (mFix && mLL != null && !mDemo && DEBUG_CASE == 0) {
            var s = Fein.here((mLL as Array)[0] as Double, (mLL as Array)[1] as Double);
            if (s != null) { mSlopeHere = s; }
        }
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

    function drawMap(dc as Graphics.Dc, range as Number, fg as Number) as Void {
        Draw.gLight = false;
        if (mFeinMap) {
            Fein.draw(dc, range, mHere as Array, mHeading, fg);
        } else {
            EigenMap.draw(dc, range, mHere as Array, mHeading, fg);
        }
        drawTop(dc, warning(range), fg);
        drawFoot(dc, range, fg);
    }

    // Kopf: Neigung hier, Gefahrenstufe, Name der Stufe oder eine Warnung.
    function drawTop(dc as Graphics.Dc, warn as String?, fg as Number) as Void {
        var h = dc.getHeight();
        var y = h * 15 / 100;
        var tile = h * 85 / 1000;
        var gap = tile / 3;
        var font = Horizon.font(Horizon.F_NAME);
        var small = Horizon.font(warn != null ? Horizon.F_LABEL : Horizon.F_BOLD);
        var txt = mSlopeHere == null ? "--" : (mSlopeHere as Number).format("%d") + "°";
        // Ohne Bericht ausschreiben: ein Strich allein wirkt wie „keine Gefahr“.
        var name = warn != null ? warn as String : (mBulletin == null ? "Kein Bericht" : Bulletin.levelName(mLevel));
        var tw = dc.getTextWidthInPixels(txt, font);
        var tot = tw + gap + tile + gap / 2 + dc.getTextWidthInPixels(name, small);
        var ph = dc.getFontHeight(font) * 95 / 100;
        var x = (dc.getWidth() - tot) / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x - ph / 3, y - ph / 2, tot + ph * 2 / 3, ph, ph / 2);
        Draw.levelTile(dc, x + tw + gap, y - tile / 2, tile, mLevel, Horizon.font(Horizon.F_WORD));
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "wert", x, y, font, txt, Graphics.TEXT_JUSTIFY_LEFT);
        Draw.text(dc, "stufe", x + tw + gap + tile + gap / 2, y, small, name, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // Neues steht FIELD_ALERT_S lang im Kopf, Dauerndes im Wechsel mit der Stufe (je 3 s).
    function warning(range as Number) as String? {
        if (mTick - mNoteTick < FIELD_ALERT_S) { return mNote; }
        var on = mTick % 6 < 3;
        if (range != mZoom && (on || mTick - mZoomTick < 3)) { return "LÄDT " + mZoom + " m"; }
        if (!on) { return null; }
        if (altOff() && mBulletin != null) { return "HÖHE PRÜFEN"; }
        return mBulletin == null && mStatus.equals("Bericht abgelaufen") ? "ABGELAUFEN" : null;
    }

    // Fuß wie SlopeMap.foot; die weite Karte vom Server kennt keinen Auslauf und sagt das auch.
    function drawFoot(dc as Graphics.Dc, range as Number, fg as Number) as Void {
        var src = mBulletin == null ? "" : (mBulletin as Dictionary)["src"] as String;
        var dem = mFeinMap ? "BEV 10 m" : "Copernicus"; // daran erkennt man auch, welche Karte man sieht
        var h = dc.getHeight();
        var y = h * 775 / 1000;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(0, y, h, h - y);
        SlopeMap.legend(dc, h / 2, h * 813 / 1000, fg);
        Horizon.line1(dc, "quelle", 0.873, src.length() > 0 ? [src + " · " + dem, dem] : [dem], Horizon.grey(4, fg), Horizon.font(Horizon.F_LABEL));
        if (mFeinMap || range <= EigenMap.FINE_MAX) {
            SlopeMap.runoutLegend(dc, h * 932 / 1000, fg);
            return;
        }
        Horizon.line1(dc, "auslauf", 0.932, ["Auslauf unbekannt"], fg, Horizon.font(Horizon.F_LABEL));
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
