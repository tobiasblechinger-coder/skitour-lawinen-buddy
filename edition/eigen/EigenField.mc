import Toybox.Activity;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Eigenbau: Neigung und Exposition an der eigenen Position, dazu die Lawinenprobleme, die der Bericht für diese Exposition und
// Höhe nennt. Keine Karte (die zeigt Garmins Kartenseite, tools/karte/).
// Keine Töne, keine Vibration, keine Vollbild-Hinweise. Laden, Bericht und Stufe kommen unverändert aus SkimateField.
class EigenField extends SkimateField {

    const SOURCE_S = 6;     // so lange stehen die Quellen unten: nach dem Start-Hinweis und wenn sich eine ändert
    const FLAT_DEG = 5;     // darunter keine Exposition
    const SHORT = ["N", "NO", "O", "SO", "S", "SW", "W", "NW"] as Array<String>;
    const LONG = ["Nord", "Nordost", "Ost", "Südost", "Süd", "Südwest", "West", "Nordwest"] as Array<String>;

    var mFix as Boolean = false;       // Position gilt jetzt (mLL behält die letzte)
    var mFein as Boolean = false;      // Neigung kommt aus den Laserdaten
    var mKeep as Boolean = false;      // Einstellung: geladene Laserdaten nach der Tour behalten
    var mLoadedTick as Number = -1000; // seit wann im Umkreis alles geladen ist
    var mLoading as Boolean = false;
    var mSource as String = "";        // zuletzt gezeigte Quellen
    var mSourceTick as Number = -1000;
    var mNote as String = "";          // kurzer Hinweis
    var mNoteTick as Number = -1000;
    var mAltOk as Boolean = false;     // Höhe ist bekannt (sonst steht in mAlt ein Startwert)
    var mFonts as Array = [null, null];
    var mSmall as Graphics.FontType? = null; // Schrift für kleine Felder
    var mSmallSize as Number = 0;

    function initialize() {
        SkimateField.initialize();
        mNoticeShown = true; // kein Vollbild über Garmins Hinweise; der Start-Hinweis steht im Feld
        Kacheln.start();
    }

    function loadSettings() as Void {
        SkimateField.loadSettings();
        var k = Application.Properties.getValue("tilesKeep");
        if (k instanceof Boolean) { mKeep = k; }
    }

    // Aktivität gespeichert oder verworfen: geladenes Gelände löschen und bis zur nächsten Tour nichts nachladen.
    function onTimerReset() as Void {
        SkimateField.onTimerReset();
        if (mKeep) { return; }
        Kacheln.gAus = true;
        Kacheln.clear();
        var have = Tiles.index();
        while (have.size() > 0) { Tiles.forget(have, have[0] as String); }
    }

    function fetchTile(at as Array) as Void { // grobe Kacheln
        if (Kacheln.gAus) {
            mTileLastTry = mTick;
            return;
        }
        SkimateField.fetchTile(at);
    }

    function compute(info as Activity.Info) as Void {
        mFix = DEBUG_POS || (info has :currentLocation && info.currentLocation != null);
        mFein = false;
        mAltOk = info.altitude != null;
        if (info.currentLocation != null) { // Kacheln der Position hier laden: weiter unten reicht der Stapelspeicher der Uhr knapp
            var at = (info.currentLocation as Position.Location).toDegrees();
            if (Fein.here(at[0], at[1]) != null) { Fein.aspect(at[0], at[1]); } else { Kacheln.here(at[0], at[1]); }
        }
        if (info.timerState == Activity.TIMER_STATE_ON) { Kacheln.gAus = false; }
        SkimateField.compute(info);
        if (mFix && mLL != null && !mDemo && DEBUG_CASE == 0 && !mFetching && !mTerrFetching && !mTileFetching) {
            Kacheln.step(mTick, (mLL as Array)[0] as Double, (mLL as Array)[1] as Double);
        }
        if (Kacheln.gMissing > 0) {
            mLoading = true;
        } else if (mLoading && Kacheln.gMissing == 0) {
            mLoading = false;
            mLoadedTick = mTick;
        }
    }

    function checkAltitude(ll as Array, haveAlt as Boolean) as Void {
        if (!haveAlt && mDemZ != null && mGrid != null && Terrain.distance(mGrid as Array, ll[0] as Double, ll[1] as Double) <= ALT_NEAR_M) {
            mAltOk = true; // dann gilt die Höhe des Geländes
        }
        SkimateField.checkAltitude(ll, haveAlt);
    }

    // Neigung hier aus den Laserdaten, wo es sie gibt. Nichts in Laufrichtung: Überall, wo sonst der Wert voraus steht, steht hier der an der Position.
    function slopeHints() as Void {
        if (mFix && mLL != null && !mDemo && DEBUG_CASE == 0) {
            var ll = mLL as Array;
            var s = Fein.here(ll[0] as Double, ll[1] as Double);
            if (s != null) {
                mFein = true;
                mSlopeHere = s;
                var a = Fein.aspect(ll[0] as Double, ll[1] as Double);
                if (a != null) { mAspect = a; }
            } else {
                var k = Kacheln.here(ll[0] as Double, ll[1] as Double);
                if (k != null) {
                    mFein = true;
                    mSlopeHere = k[0];
                    mAspect = k[1];
                }
            }
        }
        if (mSlopeHere == null || (mSlopeHere as Number) < FLAT_DEG) { mAspect = -1; } // fast eben: Richtung ohne Aussage
        mSlopeAhead = mSlopeHere;
        SkimateField.slopeHints();
    }

    // Garmins Hinweise werden nicht benutzt, also auch nicht geprüft.
    function checkAlerts(info as Activity.Info) as Void {
    }

    // Statt Vollbild, Ton und Vibration: eine kurze Zeile. Der Hang voraus entfällt ganz.
    function pushAlert(view as FieldAlert) as Void {
        if (view instanceof WetAlert) {
            note("Nassschnee im Bericht");
        } else if (view instanceof SlopeAlert && (view as SlopeAlert).isAbove()) {
            note("Steilhang oberhalb");
        }
    }

    function note(s as String) as Void {
        mNote = s;
        mNoteTick = mTick;
    }

    // Farben der Neigung wie auf der eigenen Garmin-Karte (tools/karte/typ.txt); -1 unter 30°.
    function slopeColor(v as Number) as Number {
        return v >= 45 ? 0xC23A33 : (v >= 40 ? 0xE2744F : (v >= 35 ? 0xEDBD86 : (v >= 30 ? 0xF1F0A6 : -1)));
    }

    // Lawinenprobleme (ohne "xx"), die der Bericht für diese Exposition und Höhe nennt, jedes einmal. Rund um die Höhengrenze lieber
    // ja, wie bei der Stufe; bei unglaubwürdigem Höhenmesser für beide Höhen. Ohne Exposition (flach, unbekannt) alle der Höhe, ohne
    // Höhe alle der Exposition. Leer heißt nur „nicht genannt“, nie „unkritisch“.
    function problems() as Array<String> {
        var out = [] as Array<String>;
        var ps = mBulletin == null ? null : (mBulletin as Dictionary)["p"];
        if (!(ps instanceof Array)) { return out; }
        for (var i = 0; i < ps.size(); i++) {
            var p = ps[i] as Dictionary;
            var t = p["t"] as String;
            if (t.equals("xx") || out.indexOf(t) >= 0 || (mAspect >= 0 && ((p["a"] as Number) & (1 << mAspect)) == 0)) { continue; }
            if (!mAltOk || inBand(p, mAlt) || (altOff() && inBand(p, mAlt - mAltErr))) { out.add(t); }
        }
        return out;
    }

    function inBand(p as Dictionary, alt as Number) as Boolean {
        var lb = Bulletin.boundM(p["lb"], mTreeline);
        var ub = Bulletin.boundM(p["ub"], mTreeline);
        return (lb == null || alt >= lb - Bulletin.near(p["lb"])) && (ub == null || alt < ub + Bulletin.near(p["ub"]));
    }

    // Exposition farbig: nur wenn es eine gibt und der Bericht sie mit dieser Höhe nennt.
    function marked() as Boolean { return mAspect >= 0 && problems().size() > 0; }

    // Text statt der Symbole, wenn es keine gibt.
    function noProblems() as String {
        if (mBulletin == null) { return mStatus.equals("Bericht abgelaufen") ? mStatus : "Kein Bericht"; }
        var ps = (mBulletin as Dictionary)["p"];
        if (ps instanceof Array) {
            for (var i = 0; i < ps.size(); i++) {
                if (!"xx".equals((ps[i] as Dictionary)["t"])) { return "Bericht nennt hier nichts"; }
            }
        }
        return "Siehe Bericht"; // Dienst gibt gar keine Probleme an
    }

    // Warum steht da kein Wert?
    function why() as String {
        if (!mFix) { return "Warte auf GPS"; }
        return mTerrFetching || mTileFetching ? "Lädt …" : "Keine Höhendaten";
    }

    // Stand des Nachladens, leer = nichts zu melden.
    function loading() as String {
        if (Kacheln.gAus || !mFix) { return ""; }
        if (mLoading) { return "Gelände " + (Kacheln.gAround - Kacheln.gMissing) + " von " + Kacheln.gAround; }
        return mTick - mLoadedTick < 30 && Kacheln.gAround > 0 ? "Gelände geladen" : "";
    }

    // Unterste Zeile: Neues steht FIELD_ALERT_S lang, Dauerndes im Wechsel mit der Höhe (je 3 s).
    function status() as String {
        if (mTick - mNoteTick < FIELD_ALERT_S) { return mNote; }
        var on = mTick % 6 < 3;
        if (on && altOff() && mBulletin != null) { return "Höhe prüfen"; }
        if (mTick % 12 < 3 && loading().length() > 0) { return loading(); }
        if (on && mSlopeHere != null && !mFein && !mDemo) { return "Grobe Geländedaten"; }
        return mAltOk ? mAlt.format("%d") + " m" : "";
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        if (mDebugScreen != 0 && mDebugScreen != 5) { // Testansichten wie in den anderen Ausgaben; 5 = diese Seite mit Layoutprüfung
            SkimateField.onUpdate(dc);
            return;
        }
        Draw.gLight = false;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var s = System.getDeviceSettings();
        if (dc.getWidth() < s.screenWidth * 9 / 10 || dc.getHeight() < s.screenHeight * 6 / 10) {
            screenMarker("small");
            drawSmall(dc, Graphics.COLOR_WHITE);
            return;
        }
        if (mNoticeFieldTick < 0 && mDebugScreen == 0) { mNoticeFieldTick = mTick; }
        if (noticeOn()) {
            screenMarker("notice-field");
            NoticeAlert.drawAlert(dc);
            return;
        }
        screenMarker("hang");
        if (dc has :setAntiAlias) { dc.setAntiAlias(true); }
        Draw.checkBegin();
        drawRing(dc);
        drawSlope(dc);
        drawAspect(dc);
        drawProblems(dc, problems());
        if (!drawSource(dc)) {
            Horizon.line1(dc, "hoehe", 0.86, [status()], Horizon.grey(3, Graphics.COLOR_WHITE), Horizon.font(Horizon.F_LABEL));
        }
        if (mTick >= 5 && mTick % 3 == 2) { Draw.checkEnd("hang"); }
    }

    // Ring am Rand wie die Rose im Lawinenbericht: Norden oben, das Achtel der Hangrichtung hell bzw. in der Farbe der Stufe.
    function drawRing(dc as Graphics.Dc) as Void {
        var c = dc.getWidth() / 2;
        var p = c * 9 / 100;
        for (var i = 0; i < 8; i++) {
            var on = i == mAspect;
            var m = 90 - i * 45;
            dc.setPenWidth(on ? p : p / 4);
            dc.setColor(on ? (marked() ? Draw.levelColor(mLevel) : Graphics.COLOR_WHITE) : Horizon.grey(1, Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.drawArc(c, c, c - 3 - p / 2, Graphics.ARC_COUNTER_CLOCKWISE, m - 21, m + 21);
        }
        dc.setPenWidth(1);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "nord", c, dc.getHeight() * 98 / 1000, Horizon.font(Horizon.F_LABEL), "N", Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Zusätzliche Schriftgrößen: 0 Neigung, 1 Namen unter drei Symbolen.
    function font(k as Number) as Graphics.FontType {
        if (mFonts[k] == null) {
            mFonts[k] = Graphics.getVectorFont({ :face => k == 0 ? ["BionicBold", "BionicSemiBold", "BionicSemibold", "RobotoCondensedBold"] : ["RobotoCondensedRegular", "RobotoRegular"],
                :size => System.getDeviceSettings().screenHeight * (k == 0 ? 255 : 48) / 1000 });
            if (mFonts[k] == null) { mFonts[k] = k == 0 ? Graphics.FONT_NUMBER_MILD : Graphics.FONT_XTINY; }
        }
        return mFonts[k] as Graphics.FontType;
    }

    // Neigung groß; ab 30° auf der Farbe, die der Hang auch auf der Karte hat.
    function drawSlope(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var c = dc.getWidth() / 2;
        var y = h * 275 / 1000;
        if (mSlopeHere == null) {
            dc.setColor(Horizon.grey(3, Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            Draw.text(dc, "neigung", c, y, Horizon.font(Horizon.F_NAME), "– –", Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        var v = mSlopeHere as Number;
        var f = font(0);
        var t = v.format("%d") + "°";
        var col = slopeColor(v);
        if (col >= 0) {
            var w = dc.getTextWidthInPixels(t, f) + h * 10 / 100;
            var ph = h * 23 / 100;
            dc.setColor(col, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(c - w / 2, y - ph / 2, w, ph, ph / 5);
        }
        dc.setColor(col < 0 || v >= 45 ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        Draw.text(dc, "neigung", c, y, f, t, Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Links die Gefahrenstufe, daneben die Exposition. Farbig hinterlegt = im Bericht für diese Höhe genannt.
    function drawAspect(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var y = h * 48 / 100;
        var f = Horizon.font(Horizon.F_NAME);
        var known = mAspect >= 0 && mAspect < 8;
        var t = known ? LONG[mAspect] : (mSlopeHere == null ? why() : ((mSlopeHere as Number) < FLAT_DEG ? "flach" : "–"));
        var on = known && marked();
        var tile = mBulletin == null ? 0 : h * 113 / 1000;
        var gap = tile == 0 ? 0 : h * 3 / 100;
        var w = dc.getTextWidthInPixels(t, f) + (on ? h * 6 / 100 : 0);
        var x = (dc.getWidth() - tile - gap - w) / 2;
        if (tile > 0) { Draw.levelTile(dc, x, y - tile / 2, tile, mLevel, f); }
        x += tile + gap;
        dc.setColor(known ? Graphics.COLOR_WHITE : Horizon.grey(3, Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
        if (on) {
            var ph = h * 13 / 100;
            dc.setColor(Draw.levelColor(mLevel), Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, y - ph / 2, w, ph, ph / 5);
            dc.setColor(mLevel == 5 ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        }
        Draw.text(dc, "exposition", x + w / 2, y, f, t, Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Höchstens drei Probleme nebeneinander; mehr im Wechsel (je 4 s), Punkte zeigen, dass es weitergeht.
    function drawProblems(dc as Graphics.Dc, all as Array<String>) as Void {
        var h = dc.getHeight();
        var c = dc.getWidth() / 2;
        if (all.size() == 0) {
            Horizon.line1(dc, "probleme", 0.68, [noProblems()], mBulletin == null ? Graphics.COLOR_WHITE : Horizon.grey(3, Graphics.COLOR_WHITE), Horizon.font(Horizon.F_LABEL));
            return;
        }
        var pages = (all.size() + 2) / 3;
        var page = mTick / 4 % pages;
        var ps = all.slice(page * 3, page * 3 + 3 < all.size() ? page * 3 + 3 : all.size()) as Array<String>;
        var n = ps.size();
        var st = h * (n == 2 ? 310 : 225) / 1000;
        var f = n == 3 ? font(1) : Horizon.font(Horizon.F_LABEL);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < n; i++) {
            var x = c + (2 * i - n + 1) * st / 2;
            Symbole.draw(dc, ps[i], x, h * 64 / 100, h * 5 / 100);
            Draw.text(dc, "problem" + i, x, h * 742 / 1000, f, Bulletin.problemName(ps[i]), Graphics.TEXT_JUSTIFY_CENTER);
        }
        for (var i = 0; pages > 1 && i < pages; i++) {
            dc.setColor(i == page ? Graphics.COLOR_WHITE : Horizon.grey(1, Graphics.COLOR_WHITE), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(c + (2 * i - pages + 1) * h * 15 / 1000, h * 797 / 1000, h * 7 / 1000);
        }
    }

    // Quellen von Bericht und Höhendaten: nur kurz anstelle der Höhe, nach dem Start und wenn sich etwas ändert.
    function drawSource(dc as Graphics.Dc) as Boolean {
        var a = mBulletin == null ? "" : (mBulletin as Dictionary)["src"] as String;
        var b = mSlopeHere == null ? "" : (mFein ? "Höhen: BEV" : "Höhen: Copernicus");
        if (!mSource.equals(a + b)) {
            mSource = a + b;
            mSourceTick = mTick;
        }
        if (mTick - mSourceTick >= SOURCE_S || mSource.length() == 0) { return false; }
        var f = Horizon.font(Horizon.F_LABEL);
        if (a.length() > 0) { Horizon.line1(dc, "quelle", 0.835, ["Bericht: " + a, a], Horizon.grey(3, Graphics.COLOR_WHITE), f); }
        if (b.length() > 0) { Horizon.line1(dc, "hoehen", 0.895, [b, mFein ? "BEV" : "Copernicus"], Horizon.grey(4, Graphics.COLOR_WHITE), f); }
        return true;
    }

    function smallText() as String {
        return mSlopeHere == null ? "--" : (mFein || mDemo ? "" : "~") + (mSlopeHere as Number).format("%d") + "°";
    }

    // Kleines Feld: Neigung und Exposition nebeneinander, z. B. „38° NO“. „~38°“ = grobe Geländedaten.
    function drawSmall(dc as Graphics.Dc, fg as Number) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var size = h * 48 / 100;
        if (size > w * 21 / 100) { size = w * 21 / 100; }
        if (mSmall == null || mSmallSize != size) {
            mSmallSize = size;
            mSmall = Graphics.getVectorFont({ :face => ["RobotoCondensedBold", "RobotoBold"], :size => size });
            if (mSmall == null) { mSmall = Graphics.FONT_TINY; }
        }
        var f = mSmall as Graphics.FontType;
        var o = getObscurityFlags(); // runder Rand: zur geraden Seite rücken
        var y = h / 2 + (((o & OBSCURE_TOP) != 0 ? 1 : 0) - ((o & OBSCURE_BOTTOM) != 0 ? 1 : 0)) * h / 12;
        var t = smallText();
        var a = mAspect >= 0 && mAspect < 8 ? SHORT[mAspect] : "";
        var pad = size / 5;
        var tw = dc.getTextWidthInPixels(t, f) + 2 * pad;
        var x = (w - tw - (a.length() > 0 ? pad + dc.getTextWidthInPixels(a, f) : 0)) / 2;
        var col = mSlopeHere == null ? -1 : slopeColor(mSlopeHere as Number);
        if (col >= 0) {
            dc.setColor(col, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, y - size / 2, tw, size, size / 5);
        }
        dc.setColor(col < 0 || (mSlopeHere as Number) >= 45 ? fg : Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + pad, y, f, t, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + tw + pad, y, f, a, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
