extends Node

const PATH := "user://tangdou_settings.cfg"
var _locale := "zh-CN"
var _values: Dictionary = {}


func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		var saved := str(config.get_value("ui", "locale", "zh-CN"))
		if saved in ["en", "zh-CN"]:
			_locale = saved
		if config.has_section("prefs"):
			for key: String in config.get_section_keys("prefs"):
				_values[key] = config.get_value("prefs", key)


func get_locale() -> String:
	return _locale


func set_locale(locale: String) -> void:
	if locale not in ["en", "zh-CN"]:
		return
	_locale = locale
	_persist()


func get_value(key: String, default_value: Variant = null) -> Variant:
	return _values.get(key, default_value)


func set_value(key: String, value: Variant) -> void:
	_values[key] = value
	_persist()


func _persist() -> void:
	var config := ConfigFile.new()
	config.set_value("ui", "locale", _locale)
	for key: String in _values:
		config.set_value("prefs", key, _values[key])
	if config.save(PATH) != OK:
		push_warning("Preferences could not be saved; active for current session.")
