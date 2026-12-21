extends SceneTree


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var capture_path := OS.get_environment("TANGDOU_CAPTURE_PATH")
	if capture_path.is_empty():
		capture_path = OS.get_environment("PONG_CAPTURE_PATH")
	if capture_path.is_empty():
		push_error("TANGDOU_CAPTURE_PATH must name an output PNG")
		quit(1)
		return

	var mode := OS.get_environment("TANGDOU_CAPTURE_MODE")
	if mode.is_empty():
		mode = "title"

	var portrait := OS.get_environment("TANGDOU_CAPTURE_PORTRAIT") == "1"
	if portrait:
		DisplayServer.window_set_size(Vector2i(540, 960))
		root.size = Vector2i(540, 960)

	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	if portrait:
		main.debug_set_portrait_mode(true)
	await process_frame

	var proto := load("res://scripts/net/protocol.gd")
	var q1: Array = proto.call("make_preset_arrangement", "rainbow")
	var q2: Array = proto.call("make_preset_arrangement", "grouped")
	var base_players := {
		"p1": {"connected": true, "occupied": true, "name": "甜豆小红", "lobby_ready": true, "arrangement_locked": mode != "prep", "arrangement_edits": 6, "rps_picked": true, "rematch_ready": false},
		"p2": {"connected": true, "occupied": true, "name": "糖果大蓝", "lobby_ready": true, "arrangement_locked": mode != "prep", "arrangement_edits": 9, "rps_picked": mode != "rps", "rematch_ready": true},
	}

	if mode == "lobby":
		main.debug_apply_snapshot({
			"seq": 5, "match_number": 1, "phase": "lobby", "role": "p1", "both_connected": true, "locked": false,
			"players": base_players, "spectators": 0, "event": {"seq": 1, "kind": "joined", "actor": "p2"},
		})
	elif mode == "lobby_locked":
		var solo_players := {
			"p1": {"connected": true, "occupied": true, "name": "甜豆小红", "lobby_ready": true, "arrangement_locked": false, "arrangement_edits": 0, "rps_picked": false, "rematch_ready": false},
			"p2": {"connected": false, "occupied": false, "name": "", "lobby_ready": false, "arrangement_locked": false, "arrangement_edits": 0, "rps_picked": false, "rematch_ready": false},
		}
		main.debug_apply_snapshot({
			"seq": 6, "match_number": 1, "phase": "lobby", "role": "p1", "both_connected": false, "locked": true,
			"players": solo_players, "spectators": 0, "event": {"seq": 2, "kind": "room_locked", "actor": "p1"},
		})
	elif mode in ["prep", "prep_drag"]:
		main.debug_apply_snapshot({
			"seq": 10, "match_number": 1, "phase": "prep", "role": "p1", "both_connected": true,
			"players": base_players, "spectators": 0, "event": {"seq": 1, "kind": "prep_started", "actor": ""},
			"prep": {"remaining_ms": 148000, "duration_ms": 180000, "your_queue": q1, "your_locked": false},
		})
		if mode == "prep_drag":
			for _wait: int in 4:
				await process_frame
			var ps = main.get("_prep_stage")
			var prep_slots: Array = ps.get("_slots")
			var p0: Vector2 = prep_slots[0].get_global_rect().get_center()
			var p3: Vector2 = prep_slots[3].get_global_rect().get_center() + Vector2(12.0, -10.0)
			ps._begin_drag(0, p0)
			ps._update_drag(p3)
	elif mode == "rps":
		main.debug_apply_snapshot({
			"seq": 20, "match_number": 1, "phase": "rps", "role": "p1", "both_connected": true,
			"players": base_players, "spectators": 0, "event": {"seq": 2, "kind": "rps_reveal", "actor": ""},
			"rps": {"round": 1, "your_choice": "rock", "remaining_ms": 0, "duration_ms": 10000, "timer_paused": false, "reveal": {"round": 1, "choices": {"p1": "rock", "p2": "scissors"}, "winner": "p1", "timed_out_sides": [], "remaining_ms": 1200}},
		})
	elif mode == "rps_countdown":
		var rps_players := base_players.duplicate(true)
		rps_players["p1"]["rps_picked"] = false
		rps_players["p2"]["rps_picked"] = true
		main.debug_apply_snapshot({
			"seq": 21, "match_number": 1, "phase": "rps", "role": "p1", "both_connected": true,
			"players": rps_players, "spectators": 0, "event": {"seq": 2, "kind": "rps_started", "actor": ""},
			"rps": {"round": 1, "your_choice": "", "remaining_ms": 2800, "duration_ms": 10000, "timer_paused": false, "reveal": null},
		})
	elif mode == "rps_timeout":
		main.debug_apply_snapshot({
			"seq": 22, "match_number": 1, "phase": "rps", "role": "p1", "both_connected": true,
			"players": base_players, "spectators": 0, "event": {"seq": 3, "kind": "rps_timeout_forfeit", "actor": "p2"},
			"rps": {"round": 1, "your_choice": "rock", "remaining_ms": 0, "duration_ms": 10000, "timer_paused": false, "reveal": {"round": 1, "choices": {"p1": "rock", "p2": ""}, "winner": "p1", "timed_out_sides": ["p2"], "remaining_ms": 1400}},
		})
	elif mode in ["battle", "battle_urgent", "battle_voice_incoming", "battle_voice_active"]:
		var voice_payload := {
			"status": "idle", "call_id": "", "caller": "", "callee": "",
			"ring_remaining_ms": 0, "connected_ms": 0,
			"muted": {"p1": false, "p2": false}, "notice": {"seq": 0, "kind": "", "actor": ""},
		}
		if mode == "battle_voice_incoming":
			voice_payload = {
				"status": "ringing", "call_id": "cap_call_1", "caller": "p2", "callee": "p1",
				"ring_remaining_ms": 24000, "connected_ms": 0,
				"muted": {"p1": false, "p2": false}, "notice": {"seq": 0, "kind": "", "actor": ""},
			}
		elif mode == "battle_voice_active":
			voice_payload = {
				"status": "active", "call_id": "cap_call_2", "caller": "p2", "callee": "p1",
				"ring_remaining_ms": 0, "connected_ms": 86000,
				"muted": {"p1": false, "p2": false}, "notice": {"seq": 0, "kind": "", "actor": ""},
			}
		main.debug_apply_snapshot({
			"seq": 30, "match_number": 1, "phase": "battle", "role": "p1", "both_connected": true,
			"players": base_players, "spectators": 0, "event": {"seq": 3, "kind": "attack", "actor": "p2"},
			"voice": voice_payload,
			"battle": {
				"first_turn": "p1", "current_turn": "p1", "turn_number": 5,
				"turn_remaining_ms": 4600 if mode == "battle_urgent" else 42000,
				"turn_duration_ms": 60000,
				"turn_timer_paused": false,
				"your_initial_queue": q1,
				"your_queue": q1.slice(9),
				"your_remaining": 16,
				"your_attacks": [{"turn": 1, "color": "blue", "timed_out": false}, {"turn": 3, "color": "yellow", "timed_out": false}],
				"your_incoming": [
					{
						"turn": 2, "attacker": "p2", "timed_out": false, "hit": true, "hit_index": 3,
						"removed_count": 4, "removed_beans": q1.slice(0, 4), "remaining_count": 21,
						"before_queue": q1,
					},
					{
						"turn": 4, "attacker": "p2", "timed_out": false, "hit": true, "hit_index": 4,
						"removed_count": 5, "removed_beans": q1.slice(4, 9), "remaining_count": 16,
						"before_queue": q1.slice(4),
					},
				],
				"turn_timeline": [
					{"turn": 1, "attacker": "p1", "timed_out": false}, {"turn": 2, "attacker": "p2", "timed_out": false},
					{"turn": 3, "attacker": "p1", "timed_out": false}, {"turn": 4, "attacker": "p2", "timed_out": false},
				],
			},
		})
	elif mode == "reveal":
		main.debug_apply_snapshot({
			"seq": 40, "match_number": 1, "phase": "finished", "role": "p1", "both_connected": true,
			"players": base_players, "spectators": 0, "event": {"seq": 4, "kind": "finished", "actor": "p1"},
			"reveal": {
				"winner": "p1", "first_turn": "p1",
				"initial_queues": {"p1": q1, "p2": q2},
				"final_queues": {"p1": q1.slice(9), "p2": []},
				"battle_log": [
					{"turn": 1, "attacker": "p1", "target": "p2", "color": "brown", "hit": true, "hit_index": 20, "kicked_count": 21, "kicked_beans": q2.slice(0, 21), "target_remaining": 4},
					{"turn": 2, "attacker": "p2", "target": "p1", "color": "yellow", "hit": true, "hit_index": 3, "kicked_count": 4, "kicked_beans": q1.slice(0, 4), "target_remaining": 21},
					{"turn": 3, "attacker": "p1", "target": "p2", "color": "brown", "hit": true, "hit_index": 0, "kicked_count": 1, "kicked_beans": q2.slice(21, 22), "target_remaining": 3},
					{"turn": 4, "attacker": "p2", "target": "p1", "color": "brown", "hit": true, "hit_index": 4, "kicked_count": 5, "kicked_beans": q1.slice(4, 9), "target_remaining": 16},
					{"turn": 5, "attacker": "p1", "target": "p2", "color": "brown", "hit": true, "hit_index": 2, "kicked_count": 3, "kicked_beans": q2.slice(22, 25), "target_remaining": 0},
				],
				"stats": {
					"total_turns": 5,
					"p1": {"attacks": 3, "hits": 3, "misses": 0, "kicked_total": 25, "max_kick": 21, "remaining": 16},
					"p2": {"attacks": 2, "hits": 2, "misses": 0, "kicked_total": 9, "max_kick": 5, "remaining": 0},
				},
			},
		})
		# 让复盘定格在第 1 回合踢豆高亮帧，便于审视“连同前方一起踢走”的清晰红黄高亮表现
		var reveal_stage = main.get("_reveal_stage")
		reveal_stage._auto_playing = false
		reveal_stage._jump_to_step(0, true)

	for _frame: int in 14:
		await process_frame
	await create_timer(0.2).timeout
	var image := root.get_texture().get_image()
	var error := image.save_png(capture_path)
	print("[capture] %s (%s)" % [capture_path, error_string(error)])
	root.get_node("AudioDirector").call("release_streams")
	await process_frame
	quit(0 if error == OK else 1)
