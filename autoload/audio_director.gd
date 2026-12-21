extends Node

const BrowserBgmPlayer = preload("res://scripts/manus/browser_bgm_player.gd")
const ProceduralSfx = preload("res://scripts/manus/procedural_sfx.gd")

const MAX_SFX_VOICES := 8
const MAX_UI_VOICES := 3
# 按运行时音频规范设置绝对基础增益级（位于总线推子之前，推子始终 <= 0 dB）
const MUSIC_BASE_GAIN_DB := 9.5424 # 3x
const SFX_BASE_GAIN_DB := 6.0206 # 2x

const CUES := {
	"music.title": {"path": "res://assets/audio/bgm_candy_table.mp3", "kind": "music"},
	"music.gameplay": {"path": "res://assets/audio/bgm_candy_table.mp3", "kind": "music"},
	"ui.confirm": {"path": "res://assets/audio/sfx_lock_confirm.mp3", "bus": "UI"},
	"ui.cancel": {"path": "res://assets/audio/sfx_cancel.mp3", "bus": "UI"},
	"bean.pop": {"path": "res://assets/audio/sfx_bean_pop.mp3", "bus": "SFX"},
	"rps.reveal": {"path": "res://assets/audio/sfx_rps_reveal.mp3", "bus": "SFX"},
	"battle.launch": {"path": "res://assets/audio/sfx_mystery_launch.mp3", "bus": "SFX"},
	"replay.kick": {"path": "res://assets/audio/sfx_kick_burst.mp3", "bus": "SFX"},
	"player.action": {"path": "res://assets/audio/sfx_bean_pop.mp3", "bus": "SFX"},
	"enemy.impact": {"path": "res://assets/audio/sfx_mystery_launch.mp3", "bus": "SFX"},
	"score.reward": {"path": "res://assets/audio/sfx_kick_burst.mp3", "bus": "SFX"},
	"game.pause": {"path": "res://assets/audio/sfx_bean_pop.mp3", "bus": "UI"},
	"game.victory": {"path": "res://assets/audio/sfx_victory.mp3", "bus": "SFX"},
	"game.defeat": {"path": "res://assets/audio/sfx_defeat.mp3", "bus": "SFX"},
	"timer.alarm": {"procedural": "alarm", "bus": "UI"},
	"timer.timeout": {"procedural": "timeout", "bus": "SFX"},
}

var _streams: Dictionary = {}
var _music_players: Array[BrowserBgmPlayer] = []
var _sfx_players: Array[AudioStreamPlayer] = []
var _ui_players: Array[AudioStreamPlayer] = []
var _music_index := 0
var _music_cue := ""
var _unlocked := false
var _headless := false
var _paused := false
var _music_tween: Tween
var _duck_tween: Tween
var _fanfare_duck_db := 0.0
var _last_played_cue := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_headless = DisplayServer.get_name() == "headless"
	_ensure_buses()
	for index: int in 2:
		var player := BrowserBgmPlayer.new()
		player.name = "Music%d" % index
		player.bus = "Music"
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.force_loop = true
		add_child(player)
		player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		player.finished.connect(_on_music_finished.bind(player))
		_music_players.append(player)
	for index: int in MAX_SFX_VOICES:
		_sfx_players.append(_make_player("Sfx%d" % index, "SFX"))
	for index: int in MAX_UI_VOICES:
		_ui_players.append(_make_player("Ui%d" % index, "UI"))
	_load_streams()
	TuningStore.value_changed.connect(_on_tuning_changed)
	_apply_bus_settings()


func _exit_tree() -> void:
	release_streams()


func release_streams() -> void:
	stop_music(0.0)
	for player: AudioStreamPlayer in _sfx_players + _ui_players:
		player.stop()
		player.stream = null
	for stream: AudioStream in _streams.values():
		BrowserBgmPlayer.release_cached_stream(stream)
	_streams.clear()


func register_cue(cue_id: String, resource_path: String) -> bool:
	if not CUES.has(cue_id):
		return false
	if resource_path.is_empty() or not ResourceLoader.exists(resource_path):
		unregister_cue(cue_id)
		return false
	var stream := ResourceLoader.load(resource_path) as AudioStream
	var ok := register_stream(cue_id, stream)
	if ok and CUES[cue_id].get("kind", "") == "music" and not _headless and _music_players.size() > 0:
		_music_players[0].stream = stream
		_music_players[0].buffer_key = resource_path
		_music_players[0].prepare()
	return ok


func register_stream(cue_id: String, stream: AudioStream) -> bool:
	if not CUES.has(cue_id):
		return false
	unregister_cue(cue_id)
	if stream == null:
		return false
	_streams[cue_id] = stream
	return true


func unregister_cue(cue_id: String) -> void:
	if cue_id == _music_cue:
		stop_music(0.0)
	var old_stream: AudioStream = _streams.get(cue_id)
	if old_stream != null:
		for players in [_music_players, _sfx_players, _ui_players]:
			for player in players:
				if player.stream == old_stream:
					player.stop()
					player.stream = null
		BrowserBgmPlayer.release_cached_stream(old_stream)
	_streams.erase(cue_id)


func unlock_audio() -> void:
	_unlocked = true


func play_music(cue_id: String, crossfade_seconds: float = 0.35) -> bool:
	var stream: AudioStream = _streams.get(cue_id)
	if stream == null or CUES.get(cue_id, {}).get("kind", "") != "music":
		stop_music(0.0)
		return false
	if not _unlocked and not _headless:
		return false
	var current: BrowserBgmPlayer = _music_players[_music_index]
	if current.stream == stream and (current.playing or _headless):
		_music_cue = cue_id
		return true
	_kill_music_tween()
	var old_player := current
	_music_index = 1 - _music_index
	var next_player: BrowserBgmPlayer = _music_players[_music_index]
	next_player.stop()
	next_player.stream = stream
	next_player.buffer_key = str(CUES[cue_id].get("path", cue_id))
	next_player.volume_db = -40.0 if old_player.playing else 0.0
	_music_cue = cue_id
	if _headless:
		old_player.stop()
		old_player.stream = null
		return true
	next_player.play()
	_music_tween = create_tween().set_parallel(true)
	_music_tween.tween_property(next_player, "volume_db", 0.0, maxf(0.0, crossfade_seconds))
	if old_player.playing:
		_music_tween.tween_property(old_player, "volume_db", -40.0, maxf(0.0, crossfade_seconds))
		_music_tween.chain().tween_callback(func() -> void:
			old_player.stop()
			old_player.stream = null
		)
	return true


func stop_music(fade_seconds: float = 0.25) -> void:
	_music_cue = ""
	_kill_music_tween()
	if fade_seconds <= 0.0 or _headless:
		for player: BrowserBgmPlayer in _music_players:
			player.stop()
			player.stream = null
		return
	_music_tween = create_tween().set_parallel(true)
	for player: BrowserBgmPlayer in _music_players:
		_music_tween.tween_property(player, "volume_db", -40.0, fade_seconds)
	_music_tween.chain().tween_callback(func() -> void:
		for player: BrowserBgmPlayer in _music_players:
			player.stop()
			player.stream = null
	)


func _kill_music_tween() -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = null


func play_cue(cue_id: String, pitch_scale: float = 1.0) -> bool:
	var stream: AudioStream = _streams.get(cue_id)
	if stream == null or CUES.get(cue_id, {}).get("kind", "") == "music":
		return false
	if not _unlocked and not _headless:
		return false
	_last_played_cue = cue_id
	if cue_id == "game.victory" or cue_id == "game.defeat":
		duck_music(1.85, 10.0)
	if _headless:
		return true
	var cue: Dictionary = CUES[cue_id]
	var players := _ui_players if str(cue.get("bus", "SFX")) == "UI" else _sfx_players
	var player := _claim_voice(players)
	player.stream = stream
	player.pitch_scale = clampf(pitch_scale, 0.78, 1.32)
	player.play()
	return true


func duck_music(hold_seconds: float = 1.8, duck_db: float = 10.0) -> void:
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
	if _headless:
		return
	_fanfare_duck_db = clampf(duck_db, 0.0, 24.0)
	_apply_bus_settings()
	_duck_tween = create_tween()
	_duck_tween.tween_interval(maxf(0.2, hold_seconds))
	_duck_tween.tween_method(_set_fanfare_duck_db, _fanfare_duck_db, 0.0, 0.45)


func _set_fanfare_duck_db(value: float) -> void:
	_fanfare_duck_db = maxf(0.0, value)
	_apply_bus_settings()


func get_last_played_cue() -> String:
	return _last_played_cue


func register_button(button: Button, cancel_cue: bool = false) -> void:
	if button == null or button.has_meta("audio_registered"):
		return
	button.set_meta("audio_registered", true)
	button.pressed.connect(func() -> void:
		unlock_audio()
		play_cue("ui.cancel" if cancel_cue else "ui.confirm")
	)


func set_game_paused(paused: bool) -> void:
	if _paused == paused:
		return
	_paused = paused
	_apply_bus_settings()
	if paused:
		play_cue("game.pause")


func get_cue_ids() -> Array:
	return CUES.keys()


func get_voice_capacity() -> Dictionary:
	return {"music": _music_players.size(), "sfx": _sfx_players.size(), "ui": _ui_players.size()}


func is_master_muted() -> bool:
	return bool(TuningStore.get_value("audio.master.muted", false))


func is_music_muted() -> bool:
	return bool(TuningStore.get_value("audio.music.muted", false))


func get_active_bgm_gain() -> float:
	if _music_players.is_empty():
		return 0.0
	return _music_players[_music_index]._effective_gain()


func _make_player(player_name: String, bus_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = player_name
	player.bus = bus_name
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player)
	return player


func _claim_voice(players: Array) -> AudioStreamPlayer:
	for value: Variant in players:
		var player: AudioStreamPlayer = value
		if not player.playing:
			return player
	var recycled: AudioStreamPlayer = players[0]
	recycled.stop()
	return recycled


func _load_streams() -> void:
	for cue_id: String in CUES:
		var spec: Dictionary = CUES[cue_id]
		if spec.has("procedural"):
			var kind := str(spec.procedural)
			if kind == "alarm":
				register_stream(cue_id, ProceduralSfx.alarm_beep())
			elif kind == "timeout":
				register_stream(cue_id, ProceduralSfx.timeout_buzzer())
		else:
			register_cue(cue_id, str(spec.path))


func _ensure_buses() -> void:
	var base_gains := {
		"Music": {"name": "MusicBase", "db": MUSIC_BASE_GAIN_DB},
		"SFX": {"name": "SfxBase", "db": SFX_BASE_GAIN_DB},
		"UI": {"name": "UiBase", "db": SFX_BASE_GAIN_DB},
	}
	for bus_name: String in ["Music", "SFX", "UI"]:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx < 0:
			AudioServer.add_bus()
			idx = AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, &"Master")
		var spec: Dictionary = base_gains[bus_name]
		_ensure_amplify_stage(idx, str(spec.name), float(spec.db))


func _ensure_amplify_stage(bus_idx: int, stage_name: String, gain_db: float) -> void:
	for effect_idx: int in AudioServer.get_bus_effect_count(bus_idx):
		var effect := AudioServer.get_bus_effect(bus_idx, effect_idx)
		if effect is AudioEffectAmplify and effect.resource_name == stage_name:
			effect.volume_db = gain_db
			return
	var amp := AudioEffectAmplify.new()
	amp.resource_name = stage_name
	amp.volume_db = gain_db
	AudioServer.add_bus_effect(bus_idx, amp, 0)


func _apply_bus_settings() -> void:
	var mappings := {
		"Master": "audio.master.volume_db",
		"Music": "audio.music.volume_db",
		"SFX": "audio.sfx.volume_db",
		"UI": "audio.ui.volume_db",
	}
	for bus_name: String in mappings:
		var index := AudioServer.get_bus_index(bus_name)
		if index >= 0:
			var duck := 0.0
			if bus_name == "Music":
				duck = (8.0 if _paused else 0.0) + _fanfare_duck_db
			var target_db := minf(0.0, float(TuningStore.get_value(mappings[bus_name], 0.0)))
			AudioServer.set_bus_volume_db(index, target_db - duck)
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		AudioServer.set_bus_mute(master, bool(TuningStore.get_value("audio.master.muted", false)))
	var music := AudioServer.get_bus_index("Music")
	if music >= 0:
		AudioServer.set_bus_mute(music, bool(TuningStore.get_value("audio.music.muted", false)))
	for player: BrowserBgmPlayer in _music_players:
		player._sync_controls()


func _on_tuning_changed(id: String, _requested: Variant, _active: Variant) -> void:
	if id.begins_with("audio."):
		_apply_bus_settings()


func _on_music_finished(player: BrowserBgmPlayer) -> void:
	if player == _music_players[_music_index] and not _music_cue.is_empty() and player.stream != null:
		player.play()
