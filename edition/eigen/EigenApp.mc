import Toybox.Lang;
import Toybox.WatchUi;

class EigenApp extends SkimateApp {

    function initialize() {
        SkimateApp.initialize();
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var f = new EigenField();
        mField = f;
        return [f];
    }
}
