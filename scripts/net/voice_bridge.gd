class_name VoiceBridge
extends Node

const Backend := preload("res://scripts/net/voice_bridge_backend.gd")

signal mic_ready(token: String)
signal mic_failed(token: String, code: String, reason: String)
signal signal_generated(call_id: String, signal_type: String, sdp: String, candidate: Variant)
signal rtc_state_changed(call_id: String, rtc_state: String)
signal speaking_changed(local_speaking: bool, remote_speaking: bool)

var active_call_id := ""
var rtc_state := "idle"
var local_muted := false
var local_speaking := false
var remote_speaking := false
var test_mock_mode := false

var _injected := false
var _poll_accum := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_backend()


func _process(delta: float) -> void:
	if not OS.has_feature("web") or not _injected:
		return
	_poll_accum += delta
	if _poll_accum < 0.04:
		return
	_poll_accum = 0.0
	_drain_web_events()


func is_web_voice_runtime() -> bool:
	return OS.has_feature("web")


func get_preflight_error() -> String:
	if OS.has_feature("web") and _ensure_backend():
		return str(JavaScriptBridge.eval("globalThis.__tangdouVoice ? globalThis.__tangdouVoice.getPreflightError() : ''", true))
	return ""


func set_tab_call_alert(active: bool, caller_name: String = "") -> void:
	if OS.has_feature("web") and _injected:
		JavaScriptBridge.eval(
			"globalThis.__tangdouVoice && globalThis.__tangdouVoice.setTabCallAlert(%s, %s)" % [
				"true" if active else "false",
				JSON.stringify(caller_name),
			],
			true
		)


func _ensure_backend() -> bool:
	if not OS.has_feature("web"):
		return false
	if not _injected:
		JavaScriptBridge.eval(Backend.SOURCE, true)
		_injected = true
	return _injected


func prepare_mic(token: String) -> void:
	if OS.has_feature("web") and _ensure_backend():
		JavaScriptBridge.eval("globalThis.__tangdouVoice && globalThis.__tangdouVoice.prepareMic(%s)" % JSON.stringify(token), true)
		return
	# 非 Web（原生桌面测试/无头验证）模式：立即可用，便于测试信令状态机与 UI
	call_deferred("_emit_native_mic_ready", token)


func _emit_native_mic_ready(token: String) -> void:
	mic_ready.emit(token)


func start_peer(call_id: String, is_initiator: bool, ice_servers: Array = []) -> void:
	active_call_id = call_id
	local_muted = false
	rtc_state = "connecting"
	rtc_state_changed.emit(call_id, rtc_state)
	if OS.has_feature("web") and _ensure_backend():
		var ice_json := JSON.stringify(ice_servers)
		JavaScriptBridge.eval(
			"globalThis.__tangdouVoice && globalThis.__tangdouVoice.startPeer(%s, %s, %s)" % [
				JSON.stringify(call_id),
				"true" if is_initiator else "false",
				JSON.stringify(ice_json),
			],
			true
		)
		return
	if test_mock_mode:
		rtc_state = "connected"
		rtc_state_changed.emit(call_id, rtc_state)


func handle_signal(call_id: String, signal_type: String, sdp: String = "", candidate: Variant = null) -> void:
	if call_id.is_empty() or call_id != active_call_id:
		return
	if OS.has_feature("web") and _ensure_backend():
		var cand_json := "" if candidate == null else JSON.stringify(candidate)
		JavaScriptBridge.eval(
			"globalThis.__tangdouVoice && globalThis.__tangdouVoice.handleSignal(%s, %s, %s, %s)" % [
				JSON.stringify(call_id),
				JSON.stringify(signal_type),
				JSON.stringify(sdp),
				JSON.stringify(cand_json),
			],
			true
		)


func set_muted(muted: bool) -> void:
	local_muted = muted
	if OS.has_feature("web") and _ensure_backend():
		JavaScriptBridge.eval(
			"globalThis.__tangdouVoice && globalThis.__tangdouVoice.setMuted(%s)" % ("true" if muted else "false"),
			true
		)


func set_remote_volume(volume: float) -> void:
	var clamped := clampf(volume, 0.0, 1.0)
	if OS.has_feature("web") and _ensure_backend():
		JavaScriptBridge.eval("globalThis.__tangdouVoice && globalThis.__tangdouVoice.setRemoteVolume(%s)" % str(clamped), true)


func stop(reason: String = "hangup") -> void:
	var prev_call := active_call_id
	active_call_id = ""
	local_muted = false
	rtc_state = "idle"
	if local_speaking or remote_speaking:
		local_speaking = false
		remote_speaking = false
		speaking_changed.emit(false, false)
	if OS.has_feature("web") and _injected:
		JavaScriptBridge.eval("globalThis.__tangdouVoice && globalThis.__tangdouVoice.stop(%s)" % JSON.stringify(reason), true)
	if not prev_call.is_empty():
		rtc_state_changed.emit(prev_call, "idle")


func _drain_web_events() -> void:
	var raw := str(JavaScriptBridge.eval("globalThis.__tangdouVoice ? globalThis.__tangdouVoice.drainEvents() : '[]'", true))
	if raw.is_empty() or raw == "[]":
		return
	var parser := JSON.new()
	if parser.parse(raw) != OK or not parser.data is Array:
		return
	for item: Variant in parser.data:
		if not item is Dictionary:
			continue
		var kind := str(item.get("kind", ""))
		match kind:
			"mic_ready":
				mic_ready.emit(str(item.get("token", "")))
			"mic_error":
				mic_failed.emit(str(item.get("token", "")), str(item.get("code", "mic_failed")), str(item.get("message", "无法启动麦克风。")))
			"signal":
				var cid := str(item.get("call_id", ""))
				if cid == active_call_id and not cid.is_empty():
					signal_generated.emit(cid, str(item.get("signal_type", "")), str(item.get("sdp", "")), item.get("candidate", null))
			"rtc_state":
				var cid := str(item.get("call_id", ""))
				if cid == active_call_id or active_call_id.is_empty():
					rtc_state = str(item.get("state", "idle"))
					rtc_state_changed.emit(cid, rtc_state)
			"speaking":
				local_speaking = bool(item.get("local", false))
				remote_speaking = bool(item.get("remote", false))
				speaking_changed.emit(local_speaking, remote_speaking)


func _exit_tree() -> void:
	stop("exit")
