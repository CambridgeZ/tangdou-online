extends SceneTree

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	_check(ProjectSettings.get_setting("application/config/name") == "移糖豆大作战", "exported identity")
	for path: String in [
		"res://scenes/main.tscn",
		"res://scripts/main.gd",
		"res://scripts/game/candy_theme.gd",
		"res://scripts/game/candy_slot.gd",
		"res://scripts/game/prep_stage.gd",
		"res://scripts/game/rps_stage.gd",
		"res://scripts/game/battle_stage.gd",
		"res://scripts/game/reveal_stage.gd",
		"res://scripts/net/protocol.gd",
		"res://assets/beans/bean_red.png",
		"res://assets/beans/bean_mystery.png",
		"res://assets/rps/rps_rock.png",
		"res://assets/ui/table_bg.png",
		"res://assets/audio/bgm_candy_table.mp3",
		"res://assets/audio/sfx_bean_pop.mp3",
	]:
		_check(ResourceLoader.exists(path), "pack resource: " + path)

	for path: String in [
		"res://test/test_suite.tscn",
		"res://tools/capture_native.gd",
		"res://server/authoritative_server.mjs",
	]:
		_check(not ResourceLoader.exists(path), "excluded resource: " + path)

	var packed := load("res://scenes/main.tscn") as PackedScene
	_check(packed != null, "exported main scene")
	if packed != null:
		var main := packed.instantiate()
		root.add_child(main)
		await process_frame
		var proto := load("res://scripts/net/protocol.gd")
		var q1: Array = proto.call("make_preset_arrangement", "rainbow")
		main.debug_apply_snapshot({
			"type": "state", "seq": 9, "match_number": 1, "phase": "battle", "role": "p1",
			"both_connected": true,
			"players": {
				"p1": {"connected": true, "occupied": true, "name": "甜豆小红", "lobby_ready": true, "arrangement_locked": true, "arrangement_edits": 2, "rps_picked": true, "rematch_ready": false},
				"p2": {"connected": true, "occupied": true, "name": "糖果大蓝", "lobby_ready": true, "arrangement_locked": true, "arrangement_edits": 4, "rps_picked": true, "rematch_ready": false},
			},
			"spectators": 0,
			"event": {"seq": 3, "kind": "attack", "actor": "p2"},
			"battle": {
				"first_turn": "p1", "current_turn": "p1", "turn_number": 3,
				"your_initial_queue": q1,
				"your_attacks": [{"turn": 1, "color": "red"}],
				"turn_timeline": [{"turn": 1, "attacker": "p1"}, {"turn": 2, "attacker": "p2"}],
			},
		})
		await process_frame
		_check(main.get("_phase") == "battle", "battle phase renders from exported pack")
		_check((main.get("_battle_stage") as Control).visible, "battle stage visible")
		var audio := root.get_node("AudioDirector")
		audio.call("unlock_audio")
		_check(bool(audio.call("play_music", "music.gameplay")), "bundled MP3 BGM available in pack")
		_check(bool(audio.call("play_cue", "battle.launch")), "bundled MP3 SFX available in pack")
		audio.call("release_streams")
		main.queue_free()
		await process_frame

	if _failures.is_empty():
		print("[exported-pack] PASS: Tangdou identity, stages, bundled MP3 audio, exclusions")
		quit(0)
	else:
		for failure: String in _failures:
			push_error("[exported-pack] " + failure)
		quit(1)


func _check(condition: bool, context: String) -> void:
	if not condition and context not in _failures:
		_failures.append(context)
