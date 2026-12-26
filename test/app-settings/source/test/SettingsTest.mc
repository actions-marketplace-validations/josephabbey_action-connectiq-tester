import Toybox.Application.Properties;
import Toybox.Lang;
import Toybox.Test;

module SettingsTest {

	(:test)
	function testLoadedSetting(logger as Logger) as Boolean {
		var value = Properties.getValue("testSetting");
		logger.debug("testSetting=" + value);
		Test.assertEqualMessage("custom_value", value, "Expected custom_value from settings file");
		return true;
	}
}
