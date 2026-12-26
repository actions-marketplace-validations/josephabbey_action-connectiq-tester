import Toybox.Application;
import Toybox.WatchUi;

class SettingsTestApp extends Application.AppBase {

	function initialize() {
		AppBase.initialize();
	}

	function getInitialView() {
		return [new WatchUi.View()];
	}
}
