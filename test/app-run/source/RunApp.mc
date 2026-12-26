using Toybox.Application;
import Toybox.Lang;
using Toybox.System;
using Toybox.Timer;
using Toybox.WatchUi;

class RunApp extends Application.AppBase {

	private var _timer as Timer.Timer or Null;
	private var _count as Number = 0;

	function initialize() {
		AppBase.initialize();
		System.println("APP_RUN_STARTED");
	}

	function getInitialView() {
		_timer = new Timer.Timer();
		_timer.start(method(:onTick), 500, true);
		return [new WatchUi.View()];
	}

	function onTick() as Void {
		_count += 1;
		System.println("APP_RUN_TICK_" + _count);
		if (_count == 2) {
			System.println("READY_MARKER");
		}
	}
}
