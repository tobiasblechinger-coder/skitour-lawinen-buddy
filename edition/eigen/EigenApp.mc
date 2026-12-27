import Toybox.Lang;
import Toybox.WatchUi;

class EigenApp extends SkimateApp {

    function initialize() {
        SkimateApp.initialize();
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var f = new EigenField();
        mField = f;
        return [f, new EigenDelegate(f)];
    }
}

// Tipp aufs Display = nächste Zoomstufe. Tasten bekommt ein Datenfeld von Garmin nicht.
class EigenDelegate extends WatchUi.InputDelegate {

    var mView as EigenField;

    function initialize(view as EigenField) {
        InputDelegate.initialize();
        mView = view;
    }

    function onTap(evt as WatchUi.ClickEvent) as Boolean {
        mView.zoomNext();
        WatchUi.requestUpdate();
        return true;
    }
}
