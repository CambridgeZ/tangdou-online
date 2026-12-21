extends Node

signal locale_changed(locale: String)

const PINNED_LOCALE := "zh-CN"
const CATALOG_PATH := "res://localization/zh-CN.json"

var _catalog: Dictionary = {}
var _locale := PINNED_LOCALE


func _ready() -> void:
	_catalog = _load_catalog(CATALOG_PATH)
	_locale = PINNED_LOCALE


static func detect_locale(_os_locale: String) -> String:
	return PINNED_LOCALE


static func resolve_locale(_saved: String, _os_locale: String) -> String:
	return PINNED_LOCALE


func _load_catalog(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("I18n: missing catalog " + path)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		push_error("I18n: invalid catalog " + path)
		return {}
	return parsed


func text(key: String, replacements: Dictionary = {}) -> String:
	var result := str(_catalog.get(key, key))
	for token: Variant in replacements:
		result = result.replace("{%s}" % str(token), str(replacements[token]))
	return result


func t(key: String, replacements: Dictionary = {}) -> String:
	return text(key, replacements)


func get_locale() -> String:
	return _locale


func set_locale(_locale_request: String) -> void:
	# 单语游戏：固定简体中文，保持既有接口安全无副作用。
	_locale = PINNED_LOCALE


func catalog_keys(locale: String = PINNED_LOCALE) -> Array:
	if locale != PINNED_LOCALE:
		return []
	return _catalog.keys()
