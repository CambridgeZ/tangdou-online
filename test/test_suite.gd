extends Node

const ProtocolType := preload("res://scripts/net/protocol.gd")
const WebClipboard := preload("res://scripts/manus/web_clipboard.gd")

var _failures := PackedStringArray()
var _checks := 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_identity_and_font()
	_test_arrangement_and_kick_rules()
	_test_protocol()
	await _test_main_scene_stages()
	await _test_connection_validation()
	await _test_robustness_features()
	await _test_clipboard_and_room_copy()
	_test_localization()
	_test_audio()
	AudioDirector.release_streams()
	await get_tree().process_frame
	if _failures.is_empty():
		print("[tangdou-tests] PASS: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure: String in _failures:
		push_error("[tangdou-tests] " + failure)
	print("[tangdou-tests] FAIL: %d failures across %d checks" % [_failures.size(), _checks])
	get_tree().quit(1)


func _test_identity_and_font() -> void:
	_check(ProjectSettings.get_setting("application/config/name") == "移糖豆大作战", "project identity")
	_check(not InputMap.has_action("move_up") and not InputMap.has_action("move_down"), "unused arcade actions removed")
	_check(get_tree().root.has_node("TuningStore"), "TuningStore autoload")
	_check(get_tree().root.has_node("AudioDirector"), "AudioDirector autoload")
	_check(get_tree().root.has_node("SaveStore"), "SaveStore autoload")
	_check(get_tree().root.has_node("I18n"), "I18n autoload")

	var label := Label.new()
	add_child(label)
	var font := label.get_theme_font("font")
	var expected := load("res://assets/template/fonts/ui_regular.tres") as Font
	_check(font == expected, "default control inherits project composite font")
	_check(font.has_char(0x7cd6), "project font renders Chinese characters (糖)")
	label.queue_free()


func _test_arrangement_and_kick_rules() -> void:
	var rainbow := ProtocolType.make_preset_arrangement("rainbow")
	var grouped := ProtocolType.make_preset_arrangement("grouped")
	var shuffled := ProtocolType.make_preset_arrangement("shuffle")
	_check(ProtocolType.is_valid_arrangement(rainbow), "rainbow preset has 25 beans (5 per color)")
	_check(ProtocolType.is_valid_arrangement(grouped), "grouped preset has 25 beans (5 per color)")
	_check(ProtocolType.is_valid_arrangement(shuffled), "shuffle preset has 25 beans (5 per color)")
	_check(not ProtocolType.is_valid_arrangement(["red", "green"]), "short queue rejected")

	# 从队底数到第一颗目标颜色，连同它和前面全部踢走，后面前移补位
	var sample := ["red", "green", "blue", "yellow", "brown", "blue"]
	var res1 := ProtocolType.apply_kick_from_bottom(sample, "blue")
	_check(res1.hit and res1.hit_index == 2 and res1.kicked_count == 3, "kick hits first blue at index 2 and removes 3 beans")
	_check(res1.remaining == ["yellow", "brown", "blue"], "remaining beans shift forward preserving order")
	var res2 := ProtocolType.apply_kick_from_bottom(res1.remaining, "red")
	_check((not res2.hit) and res2.kicked_count == 0 and res2.remaining.size() == 3, "missing color kicks 0 beans and keeps queue intact")
	var res3 := ProtocolType.apply_kick_from_bottom(res2.remaining, "blue")
	_check(res3.hit and res3.kicked_count == 3 and res3.remaining.is_empty(), "hitting last bean clears the entire queue")


func _test_protocol() -> void:
	_check(ProtocolType.parse_packet("not json").is_empty(), "invalid JSON rejected")
	_check(ProtocolType.parse_packet('{"type":"unknown"}').is_empty(), "unknown message rejected")
	_check(ProtocolType.valid_room("CANDY1") and not ProtocolType.valid_room("A/B"), "room grammar")

	var welcome := {
		"type": "welcome", "marker": ProtocolType.BUILD, "room": "ABCD",
		"role": "p1", "resume_token": "0123456789abcdef",
		"rules": {"queue_length": 25, "beans_per_color": 5, "prep_duration_ms": 180000, "colors": ProtocolType.COLORS},
	}
	_check(not ProtocolType.decode(JSON.stringify(welcome), "ABCD", -1).is_empty(), "valid welcome accepted")
	welcome.role = "invalid_role"
	_check(ProtocolType.decode(JSON.stringify(welcome), "ABCD", -1).is_empty(), "invalid role rejected")

	var state := _make_sample_state("battle", 5)
	_check(not ProtocolType.decode(JSON.stringify(state), "ABCD", 4).is_empty(), "valid battle state accepted")
	_check(ProtocolType.decode(JSON.stringify(state), "ABCD", 5).is_empty(), "stale snapshot rejected")
	_check(ProtocolType.decode(JSON.stringify(state), "OTHER", 4).is_empty(), "cross-room snapshot rejected")

	var err := {"type": "error", "marker": ProtocolType.BUILD, "room": "ABCD", "code": "invalid_message"}
	_check(not ProtocolType.decode(JSON.stringify(err), "ABCD", 5).is_empty(), "scoped error accepted")
	var voice_err := {"type": "error", "marker": ProtocolType.BUILD, "room": "ABCD", "code": "voice_peer_offline"}
	_check(not ProtocolType.decode(JSON.stringify(voice_err), "ABCD", 5).is_empty(), "voice_peer_offline error accepted")
	err.code = "unknown_err"
	_check(ProtocolType.decode(JSON.stringify(err), "ABCD", 5).is_empty(), "unknown error rejected")

	var voice_sig := {"type": "voice_signal", "marker": ProtocolType.BUILD, "room": "ABCD", "call_id": "call1234", "from": "p2", "signal_type": "offer", "sdp": "v=0\r\n"}
	_check(not ProtocolType.decode(JSON.stringify(voice_sig), "ABCD", 5).is_empty(), "valid voice_signal offer accepted")
	var voice_ice := {"type": "voice_signal", "marker": ProtocolType.BUILD, "room": "ABCD", "call_id": "call1234", "from": "p1", "signal_type": "ice", "candidate": {"candidate": "candidate:1", "sdpMid": "0"}}
	_check(not ProtocolType.decode(JSON.stringify(voice_ice), "ABCD", 5).is_empty(), "valid voice_signal ice accepted")
	voice_sig.signal_type = "bad_type"
	_check(ProtocolType.decode(JSON.stringify(voice_sig), "ABCD", 5).is_empty(), "invalid voice_signal type rejected")


func _test_main_scene_stages() -> void:
	var packed := load("res://scenes/main.tscn") as PackedScene
	_check(packed != null, "main scene loads")
	if packed == null:
		return
	var main := packed.instantiate()
	add_child(main)
	await get_tree().process_frame

	# 标题页默认可见
	_check((main.get("_menu") as Control).visible, "title menu visible on launch")
	var quick_btn := main.get("_quick_start_btn") as Button
	_check(quick_btn != null and quick_btn.visible and "快速开始" in quick_btn.text, "title screen exposes Quick Start match button")

	# 依次测试 5 大阶段快照渲染
	for phase: String in ["lobby", "prep", "rps", "battle", "finished"]:
		var snap := _make_sample_state(phase, 10)
		snap["role"] = "p1"
		main.debug_apply_snapshot(snap)
		await get_tree().process_frame
		_check(main.get("_phase") == phase, "main enters phase: " + phase)
		if phase == "lobby":
			var lock_btn := main.get("_lobby_lock_btn") as Button
			var hud_lock := main.get("_hud_lock_pill") as Control
			_check(lock_btn != null and not lock_btn.disabled and "公开房间" in lock_btn.text, "public lobby shows unlocked toggle button for players")
			_check(hud_lock != null and not hud_lock.visible, "hud lock pill hidden while room is public")
			var locked_snap := _make_sample_state("lobby", 11)
			locked_snap["role"] = "p1"
			locked_snap["locked"] = true
			locked_snap["both_connected"] = false
			locked_snap["players"]["p2"] = {"connected": false, "occupied": false, "name": "", "lobby_ready": false, "arrangement_locked": false, "arrangement_edits": 0, "rps_picked": false, "rematch_ready": false}
			main.debug_apply_snapshot(locked_snap)
			await get_tree().process_frame
			_check(bool(main.get("_room_locked")) and "已上锁" in lock_btn.text and hud_lock.visible, "locked lobby updates lock button and shows hud lock pill")
			var spec_snap := locked_snap.duplicate(true)
			spec_snap["role"] = "spectator"
			spec_snap["seq"] = 12
			main.debug_apply_snapshot(spec_snap)
			await get_tree().process_frame
			_check(lock_btn.disabled, "spectator sees read-only disabled room lock button")
		if phase == "prep":
			var ps = main.get("_prep_stage")
			var prep_slots: Array = ps.get("_slots")
			var updated_count := [0]
			var on_updated := func(_q: Array) -> void: updated_count[0] += 1
			ps.arrangement_updated.connect(on_updated)
			# 初始为 rainbow 预设：前 5 颗依次为 1:red 2:green 3:blue 4:yellow 5:brown
			var q_init: Array = ps.get("_queue")
			_check(q_init.slice(0, 5) == ["red", "green", "blue", "yellow", "brown"], "prep starts with 1-5 rainbow prefix [red, green, blue, yellow, brown]")
			# 样例 1：实时把 #1(red) 拖到 #4(yellow) 位置 -> 2 3 4 1 5 ([green, blue, yellow, red, brown])
			var p0: Vector2 = prep_slots[0].get_global_rect().get_center()
			var p3: Vector2 = prep_slots[3].get_global_rect().get_center()
			ps._begin_drag(0, p0)
			_check(bool(ps.get("_is_dragging")) and (ps.get("_drag_ghost") as Control).visible, "live drag shows floating bean card")
			_check(prep_slots[0].highlight_mode == "drag_placeholder", "drag origin becomes glowing insertion placeholder")
			ps._update_drag(p3)
			var q_mid: Array = ps.get("_queue")
			_check(int(ps.get("_drag_current_idx")) == 3 and prep_slots[3].highlight_mode == "drag_placeholder", "dragging over #4 moves placeholder to #4 in real time")
			_check(q_mid.slice(0, 5) == ["green", "blue", "yellow", "red", "brown"], "drag 1 -> 4 shifts 2,3,4 forward yielding 2 3 4 1 5")
			_check(prep_slots[0].is_sliding() and prep_slots[1].is_sliding() and prep_slots[2].is_sliding(), "shifted beans #1..#3 play smooth FLIP slide animations")
			_check(updated_count[0] == 0, "live dragging defers network arrangement_updated until release")
			# 模拟布阵期间服务器心跳刷新：不得打断正在进行的实时拖拽
			var prep_hb := _make_sample_state("prep", 99)
			prep_hb["role"] = "p1"
			prep_hb["prep"]["remaining_ms"] = 141000
			main.debug_apply_snapshot(prep_hb)
			_check(bool(ps.get("_is_dragging")) and int(ps.get("_drag_current_idx")) == 3 and prep_slots[3].highlight_mode == "drag_placeholder", "server heartbeat during prep preserves active drag state")
			ps._finish_drag()
			_check((not bool(ps.get("_is_dragging"))) and (not (ps.get("_drag_ghost") as Control).visible), "releasing drag hides floating bean card")
			_check(prep_slots[3].highlight_mode == "normal" and prep_slots[3].is_sliding(), "released bean seamlessly hands off from floating card into slot #4")
			_check(updated_count[0] == 1 and ProtocolType.is_valid_arrangement(ps.get("_queue")), "drop emits single arrangement_updated and preserves valid 25-bean count")
			# 还原初始序列后测试样例 2：把 #5(brown) 移到 #2(green) -> 1 5 2 3 4 ([red, brown, green, blue, yellow])
			ps._apply_preset("rainbow")
			var p4: Vector2 = prep_slots[4].get_global_rect().get_center()
			var p1: Vector2 = prep_slots[1].get_global_rect().get_center()
			ps._begin_drag(4, p4)
			ps._update_drag(p1)
			ps._finish_drag()
			_check((ps.get("_queue") as Array).slice(0, 5) == ["red", "brown", "green", "blue", "yellow"], "drag 5 -> 2 shifts 2,3,4 backward yielding 1 5 2 3 4")
			# 测试取消拖拽自动恢复原序列
			var before_cancel: Array = (ps.get("_queue") as Array).duplicate()
			ps._begin_drag(0, p0)
			ps._update_drag(prep_slots[6].get_global_rect().get_center())
			ps._cancel_drag(true, true)
			_check(ps.get("_queue") == before_cancel and not bool(ps.get("_is_dragging")), "canceling drag cleanly restores previous bean order")
			# 测试点击选中再点目标位同样遵循插入顺移逻辑（跨行 #1 -> #6）
			ps._apply_preset("rainbow")
			ps._handle_slot_click(0)
			_check(int(ps.get("_selected_idx")) == 0, "clicking #1 selects slot #1")
			ps._handle_slot_click(5)
			_check(int(ps.get("_selected_idx")) == -1 and (ps.get("_queue") as Array).slice(0, 6) == ["green", "blue", "yellow", "brown", "red", "red"], "click-to-move 1 -> 6 inserts across rows and shifts intervening beans forward")
			_check(ProtocolType.is_valid_arrangement(ps.get("_queue")), "cross-row insert preserves valid 5-per-color invariant")
			ps.arrangement_updated.disconnect(on_updated)
		if phase == "rps":
			var rs = main.get("_rps_stage")
			_check((rs.get("_timer_label") as Label).text == "00:08", "RPS 10s timer formats remaining seconds cleanly")
			# 模拟尚未出拳且进入最后 3 秒紧急态：应切换提示、触发一次警报且同一秒不重复触发
			var rps_urgent := _make_sample_state("rps", 101)
			rps_urgent["role"] = "p1"
			rps_urgent["players"]["p1"]["rps_picked"] = false
			rps_urgent["rps"] = {"round": 1, "your_choice": "", "remaining_ms": 2800, "duration_ms": 10000, "timer_paused": false, "reveal": null}
			main.debug_apply_snapshot(rps_urgent)
			await get_tree().process_frame
			_check((rs.get("_timer_label") as Label).text == "00:03", "RPS urgent timer rounds 2.8s to 00:03")
			_check((rs.get("_timer_caption") as Label).text == "快出拳!", "RPS urgent timer switches caption to urgent prompt")
			_check(int(rs.get("_last_alarm_second")) == 3 and AudioDirector.get_last_played_cue() == "timer.alarm", "RPS 3-second alarm triggers at 3s")
			rs._process(1.0)
			_check((rs.get("_timer_label") as Label).text == "00:02" and int(rs.get("_last_alarm_second")) == 2, "RPS alarm advances once per second to 2s")
			var rps_hb := rps_urgent.duplicate(true)
			rps_hb["seq"] = 102
			rps_hb["rps"]["remaining_ms"] = 1700
			main.debug_apply_snapshot(rps_hb)
			_check(int(rs.get("_last_alarm_second")) == 2, "RPS server heartbeat inside same second does not duplicate alarm")
			# 模拟对手 10 秒超时未出拳自动判负 -> 己方赢得先手
			var rps_opp_to := _make_sample_state("rps", 103)
			rps_opp_to["role"] = "p1"
			rps_opp_to["rps"] = {
				"round": 1, "your_choice": "rock", "remaining_ms": 0, "duration_ms": 10000, "timer_paused": false,
				"reveal": {"round": 1, "choices": {"p1": "rock", "p2": ""}, "winner": "p1", "timed_out_sides": ["p2"], "remaining_ms": 1200},
			}
			main.debug_apply_snapshot(rps_opp_to)
			await get_tree().process_frame
			_check((rs.get("_result_label") as Label).text.find("超时未出拳") >= 0 and (rs.get("_result_label") as Label).text.find("你赢得先手") >= 0, "RPS reveal shows opponent timeout auto-forfeit and player win")
			_check((rs.get("_right_status") as Label).text == "超时未出拳（判负）", "timed-out opponent card clearly labeled as auto-forfeit")
			_check(AudioDirector.get_last_played_cue() == "timer.timeout", "RPS timeout reveal plays timer.timeout SFX")
			# 模拟己方 10 秒超时未出拳自动判负 -> 对手赢得先手
			var rps_self_to := _make_sample_state("rps", 104)
			rps_self_to["role"] = "p1"
			rps_self_to["rps"] = {
				"round": 2, "your_choice": "", "remaining_ms": 0, "duration_ms": 10000, "timer_paused": false,
				"reveal": {"round": 2, "choices": {"p1": "", "p2": "paper"}, "winner": "p2", "timed_out_sides": ["p1"], "remaining_ms": 1200},
			}
			main.debug_apply_snapshot(rps_self_to)
			await get_tree().process_frame
			_check((rs.get("_result_label") as Label).text.find("自动判负") >= 0 and (rs.get("_left_status") as Label).text == "超时未出拳（判负）", "self timeout auto-forfeit clearly shown on banner and player card")
			# 模拟双方均超时未出拳 -> 平局重赛
			var rps_both_to := _make_sample_state("rps", 105)
			rps_both_to["role"] = "p1"
			rps_both_to["rps"] = {
				"round": 3, "your_choice": "", "remaining_ms": 0, "duration_ms": 10000, "timer_paused": false,
				"reveal": {"round": 3, "choices": {"p1": "", "p2": ""}, "winner": "tie", "timed_out_sides": ["p1", "p2"], "remaining_ms": 1200},
			}
			main.debug_apply_snapshot(rps_both_to)
			await get_tree().process_frame
			_check((rs.get("_result_label") as Label).text.find("双方均 10 秒超时") >= 0, "double timeout reveals clear tie rematch prompt")
		if phase == "battle":
			var bs = main.get("_battle_stage")
			_check((bs.get("_my_remaining_label") as Label).text == "剩余 21 / 25", "defender sees live remaining count immediately")
			var slots: Array = bs.get("_my_slots")
			_check(slots[0].color_id == "brown" and slots[20].color_id == "brown", "surviving beans shift forward to #1..#21")
			_check(slots[21].highlight_mode == "empty" and slots[24].highlight_mode == "empty", "removed tail slots render as empty")
			_check((bs.get("_damage_title_label") as Label).text.find("4 颗被踢走") >= 0, "incoming damage banner lists exact removed count")
			# 推送一轮新受击快照，确认立刻进入被踢高亮预览态
			var hit_snap := _make_sample_state("battle", 11)
			hit_snap["role"] = "p1"
			var q_after: Array = hit_snap["battle"]["your_queue"]
			var next_removed := q_after.slice(0, 5)
			hit_snap["battle"]["turn_number"] = 5
			hit_snap["battle"]["your_queue"] = q_after.slice(5)
			hit_snap["battle"]["your_remaining"] = 16
			hit_snap["battle"]["your_incoming"].append({
				"turn": 4, "attacker": "p2", "hit": true, "hit_index": 4,
				"removed_count": 5, "removed_beans": next_removed, "remaining_count": 16,
				"before_queue": q_after,
			})
			hit_snap["battle"]["turn_timeline"].append({"turn": 3, "attacker": "p1"})
			hit_snap["battle"]["turn_timeline"].append({"turn": 4, "attacker": "p2"})
			main.debug_apply_snapshot(hit_snap)
			await get_tree().process_frame
			_check(bool(bs.get("_showing_kick_preview")), "fresh incoming hit enters immediate kick highlight preview")
			_check(slots[0].highlight_mode == "kicked" and slots[4].highlight_mode == "target", "kicked and hit slots highlighted for defender")
			_check((bs.get("_my_remaining_label") as Label).text == "剩余 16 / 25", "remaining badge updates to 16 / 25")

			# 验证 60 秒思考计时器：正常倒数 -> 倒数 5 秒触发警报且不重复触发 -> 对手超时放弃展示
			_check((bs.get("_turn_timer_label") as Label).text == "00:42", "battle turn timer formats remaining seconds cleanly")
			var urgent_snap := hit_snap.duplicate(true)
			urgent_snap["seq"] = 12
			urgent_snap["battle"]["turn_remaining_ms"] = 4800
			main.debug_apply_snapshot(urgent_snap)
			await get_tree().process_frame
			_check((bs.get("_turn_timer_label") as Label).text == "00:05", "urgent timer rounds to 00:05")
			_check((bs.get("_turn_timer_caption") as Label).text == "快出招!", "urgent timer switches caption to urgent prompt")
			_check(int(bs.get("_last_alarm_second")) == 5, "5-second countdown alarm triggers at 5s")
			bs._process(1.0)
			_check((bs.get("_turn_timer_label") as Label).text == "00:04" and int(bs.get("_last_alarm_second")) == 4, "alarm advances once per second to 4s")
			# 模拟服务端 500ms 心跳再次发来 3.7s：同一秒不得重复响警报
			var hb_snap := urgent_snap.duplicate(true)
			hb_snap["seq"] = 13
			hb_snap["battle"]["turn_remaining_ms"] = 3700
			main.debug_apply_snapshot(hb_snap)
			_check(int(bs.get("_last_alarm_second")) == 4, "server heartbeat inside same second does not duplicate alarm")
			# 模拟对手超时放弃回合
			var to_snap := hb_snap.duplicate(true)
			to_snap["seq"] = 14
			to_snap["battle"]["turn_number"] = 6
			to_snap["battle"]["turn_remaining_ms"] = 60000
			to_snap["battle"]["your_incoming"].append({
				"turn": 5, "attacker": "p2", "timed_out": true, "hit": false, "hit_index": -1,
				"removed_count": 0, "removed_beans": [], "remaining_count": 16, "before_queue": to_snap["battle"]["your_queue"],
			})
			to_snap["battle"]["turn_timeline"].append({"turn": 5, "attacker": "p2", "timed_out": true})
			main.debug_apply_snapshot(to_snap)
			await get_tree().process_frame
			_check((bs.get("_damage_title_label") as Label).text.find("超时放弃") >= 0, "defender damage banner shows opponent timeout safely")
			_check((bs.get("_turn_timer_label") as Label).text == "01:00" and int(bs.get("_last_alarm_second")) == 6, "new turn resets 60s timer and 5s alarm latch")
	_check((main.get("_reveal_stage") as Control).visible, "reveal stage visible in finished phase")
	_check(AudioDirector.get_last_played_cue() == "game.victory", "winner triggers dedicated game.victory SFX")

	# 验证失败方进入结算时触发独立 game.defeat 音效
	var loss_snap := _make_sample_state("finished", 15)
	loss_snap["role"] = "p1"
	loss_snap["match_number"] = 2
	loss_snap["reveal"]["winner"] = "p2"
	main.debug_apply_snapshot(loss_snap)
	await get_tree().process_frame
	_check(AudioDirector.get_last_played_cue() == "game.defeat", "loser triggers dedicated game.defeat SFX")

	# 验证游玩顶部 HUD 的 BGM 开关与全静音快捷按钮实时生效
	var prev_master := bool(TuningStore.get_value("audio.master.muted", false))
	var prev_music := bool(TuningStore.get_value("audio.music.muted", false))
	TuningStore.set_values({"audio.master.muted": false, "audio.music.muted": false}, false)
	var hud_bgm := main.get("_hud_bgm_btn") as Button
	var hud_mute := main.get("_hud_mute_btn") as Button
	_check(hud_bgm != null and hud_bgm.visible and hud_bgm.text == "BGM:开", "HUD BGM toggle starts enabled")
	_check(hud_mute != null and hud_mute.visible and hud_mute.text == "声音:开", "HUD master mute toggle starts unmuted")
	hud_bgm.pressed.emit()
	_check(AudioDirector.is_music_muted() and not AudioDirector.is_master_muted(), "clicking HUD BGM mutes only Music")
	_check(hud_bgm.text == "BGM:关" and hud_mute.text == "声音:开", "HUD labels reflect BGM off while SFX stay on")
	hud_mute.pressed.emit()
	_check(AudioDirector.is_master_muted() and hud_mute.text == "已静音", "clicking HUD mute silences whole game")
	hud_bgm.pressed.emit()
	_check((not AudioDirector.is_master_muted()) and (not AudioDirector.is_music_muted()), "clicking HUD BGM while muted restores audio and BGM")
	_check(hud_bgm.text == "BGM:开" and hud_mute.text == "声音:开", "HUD labels restored cleanly")
	TuningStore.set_values({"audio.master.muted": prev_master, "audio.music.muted": prev_music}, false)
	SaveStore.set_value("audio.master.muted", prev_master)
	SaveStore.set_value("audio.music.muted", prev_music)

	# 验证双人语音连麦 HUD 按钮与来电接受/拒绝/连麦闭麦/挂断 UI 状态联动
	var voice_btn := main.get("_voice_action_btn") as Button
	var voice_pill := main.get("_voice_live_pill") as Control
	var voice_mute := main.get("_voice_mute_btn") as Button
	var voice_hangup := main.get("_voice_hangup_btn") as Button
	var voice_overlay := main.get("_voice_overlay") as Control
	var voice_accept := main.get("_voice_accept_btn") as Button
	var voice_reject := main.get("_voice_reject_btn") as Button
	var voice_cancel := main.get("_voice_cancel_btn") as Button
	_check(voice_btn != null and voice_btn.visible and voice_btn.text == "语音连麦", "HUD voice invite button visible for players")
	_check(not voice_overlay.visible and not voice_pill.visible, "voice overlay and live pill hidden while idle")

	# 模拟收到对手语音连麦邀请（来电态）
	var incoming_snap := _make_sample_state("battle", 20)
	incoming_snap["role"] = "p1"
	incoming_snap["voice"] = {
		"status": "ringing", "call_id": "call_abc1", "caller": "p2", "callee": "p1",
		"ring_remaining_ms": 24000, "connected_ms": 0,
		"muted": {"p1": false, "p2": false}, "notice": {"seq": 0, "kind": "", "actor": ""},
	}
	main.debug_apply_snapshot(incoming_snap)
	await get_tree().process_frame
	_check(voice_overlay.visible and voice_accept.visible and voice_reject.visible and not voice_cancel.visible, "incoming call shows accept & reject buttons without blocking gameplay")
	_check(voice_btn.text == "来电邀请!", "HUD button highlights incoming call")

	# 模拟己方发起语音连麦（呼叫中）
	var outgoing_snap := _make_sample_state("battle", 21)
	outgoing_snap["role"] = "p1"
	outgoing_snap["voice"] = {
		"status": "ringing", "call_id": "call_abc2", "caller": "p1", "callee": "p2",
		"ring_remaining_ms": 28000, "connected_ms": 0,
		"muted": {"p1": false, "p2": false}, "notice": {"seq": 0, "kind": "", "actor": ""},
	}
	main.debug_apply_snapshot(outgoing_snap)
	await get_tree().process_frame
	_check(voice_overlay.visible and voice_cancel.visible and not voice_accept.visible, "outgoing call shows cancel button")
	_check(voice_btn.text == "呼叫中…", "HUD button shows calling status")

	# 模拟双方接受进入连麦态（显示连麦计时、开麦/闭麦与挂断）
	var active_snap := _make_sample_state("battle", 22)
	active_snap["role"] = "p1"
	active_snap["voice"] = {
		"status": "active", "call_id": "call_abc2", "caller": "p1", "callee": "p2",
		"ring_remaining_ms": 0, "connected_ms": 15000,
		"muted": {"p1": false, "p2": false}, "notice": {"seq": 0, "kind": "", "actor": ""},
	}
	main.debug_apply_snapshot(active_snap)
	await get_tree().process_frame
	_check(voice_pill.visible and voice_mute.visible and voice_hangup.visible and not voice_btn.visible, "active call shows live pill, mic toggle and hangup")
	_check(not voice_overlay.visible, "invite card hides automatically once call is active")
	_check(voice_mute.text == "麦:开", "mic starts unmuted")
	voice_mute.pressed.emit()
	_check(voice_mute.text == "麦:闭" and bool(main.get("_voice_local_muted")), "clicking mic toggle switches to muted")

	# 模拟对手拒绝后弹出提示条
	var rejected_snap := _make_sample_state("battle", 23)
	rejected_snap["role"] = "p1"
	rejected_snap["voice"] = {
		"status": "idle", "call_id": "", "caller": "", "callee": "",
		"ring_remaining_ms": 0, "connected_ms": 0,
		"muted": {"p1": false, "p2": false}, "notice": {"seq": 1, "kind": "rejected", "actor": "p2"},
	}
	main.debug_apply_snapshot(rejected_snap)
	await get_tree().process_frame
	_check(voice_btn.visible and not voice_pill.visible, "idle call restores invite button")
	_check(voice_overlay.visible and (main.get("_voice_card_desc") as Label).text.find("婉拒") >= 0, "rejected notice displays clear Chinese feedback")

	# 观战席位不显示双人语音连麦按钮
	var spec_snap := _make_sample_state("battle", 24)
	spec_snap["role"] = "spectator"
	main.debug_apply_snapshot(spec_snap)
	await get_tree().process_frame
	_check(not voice_btn.visible and not voice_pill.visible and not voice_overlay.visible, "spectator does not see private voice controls")
	var restore_snap := _make_sample_state("battle", 25)
	restore_snap["role"] = "p1"
	main.debug_apply_snapshot(restore_snap)
	await get_tree().process_frame

	# 验证服务器拒绝错误展示友好中文提示
	main._handle_packet(JSON.stringify({"type": "error", "marker": ProtocolType.BUILD, "room": main.get("_room_code"), "code": "invalid_message"}))
	_check(main.get("_status_key") == "service.error" and not main.get("_playing"), "service error enters stable reconnect prompt")

	# 验证桌面横屏 <-> 手机竖屏自适应切换机制（视口基准尺寸、双行顶栏、竖屏单栏堆叠及切回横屏恢复）
	_check(not bool(main.get("_is_portrait")), "starts in desktop landscape layout at 1280x720")
	main.debug_set_portrait_mode(true)
	await get_tree().process_frame
	_check(bool(main.get("_is_portrait")), "switches cleanly into portrait layout mode")
	_check(get_tree().root.content_scale_size == Vector2i(540, 960), "portrait mode updates root content_scale_size to 540x960")
	_check(bool((main.get("_hud_outer_box") as BoxContainer).vertical), "portrait mode stacks top HUD into compact two-row layout")
	_check(bool((main.get("_title_cols") as BoxContainer).vertical), "portrait mode stacks title screen into single column")
	_check(bool((main.get("_battle_stage").get("_mid_box") as BoxContainer).vertical), "portrait mode stacks battle queue above opponent mystery strip")
	_check(bool((main.get("_battle_stage").get("_atk_outer") as BoxContainer).vertical), "portrait mode places confirm CTA below 5 color buttons")
	_check(bool((main.get("_prep_stage").get("_footer_box") as BoxContainer).vertical), "portrait mode stacks prep presets above full-width lock CTA")
	_check(bool((main.get("_reveal_stage").get("_queues_box") as BoxContainer).vertical), "portrait mode stacks reveal queues vertically")
	main.debug_set_portrait_mode(false)
	await get_tree().process_frame
	_check((not bool(main.get("_is_portrait"))) and get_tree().root.content_scale_size == Vector2i(1280, 720), "switching back restores 1280x720 landscape layout")
	main.debug_reset_responsive_mode()

	main.queue_free()
	await get_tree().process_frame


func _test_robustness_features() -> void:
	var scene := load("res://scenes/main.tscn") as PackedScene
	var main := scene.instantiate()
	add_child(main)
	await get_tree().process_frame

	var prev_tokens: Variant = SaveStore.get_value("net.resume_tokens", {})
	var prev_recent: Variant = SaveStore.get_value("net.recent_match", {})
	SaveStore.set_value("net.resume_tokens", {})
	SaveStore.set_value("net.recent_match", {})

	# 1. 持久化 resume_token + 过期清理 + 标题页「最近未结束的对局」一键恢复卡
	main.set("_room_code", "RBT123")
	main.set("_role", "p1")
	main.set("_resume_token", "tok_persist_abc")
	main.get("_connection").endpoint = "ws://127.0.0.1:8788/ws"
	main._store_resume_token()
	_check(main._load_resume_token("RBT123", "ws://127.0.0.1:8788/ws") == "tok_persist_abc", "resume token persists across reloads")
	_check(main._load_resume_token("RBT123", "ws://other-host:8788/ws") == "", "resume token isolates by endpoint")

	var prep_snap := _make_sample_state("prep", 40)
	prep_snap["role"] = "p1"
	prep_snap["both_connected"] = false
	prep_snap["players"]["p2"]["connected"] = false
	prep_snap["prep"]["timer_paused"] = true
	prep_snap["offline_recovery"] = {
		"target_side": "p2",
		"grace_remaining_ms": 0,
		"grace_expired": true,
		"can_claim_win": true,
		"takeover_code": "A2B3C4",
		"takeover_remaining_ms": 295000,
	}
	main.debug_apply_snapshot(prep_snap)
	await get_tree().process_frame

	# 2. 布阵阶段对手掉线自动暂停倒计时 UI
	var ps: Node = main.get("_prep_stage")
	_check((ps.get("_timer_caption") as Label).text == "布阵已暂停", "prep stage shows paused timer caption when opponent disconnects")
	_check((ps.get("_opponent_status") as Label).text.find("已暂停") >= 0, "prep opponent pill explains timer pause")

	# 3. 对手掉线超时策略条（继续等待 / 判胜结束 / 刷新口令 / 复制口令）
	_check((main.get("_recovery_actions_row") as Control).visible, "offline recovery action bar visible for online player")
	_check((main.get("_recovery_wait_btn") as Control).visible and (main.get("_recovery_win_btn") as Control).visible, "keep_waiting and claim_win buttons shown after grace expiry")
	_check((main.get("_recovery_copy_code_btn") as Control).visible and (main.get("_alert_label") as Label).text.find("A2B3C4") >= 0, "takeover code displayed with copy button")

	# 4. 观战者仅在 takeover_available=true 时显示 6 位接管口令输入框
	var spec_takeover := _make_sample_state("prep", 41)
	spec_takeover["role"] = "spectator"
	spec_takeover["both_connected"] = false
	spec_takeover["takeover_available"] = true
	spec_takeover["offline_recovery"] = null
	main.debug_apply_snapshot(spec_takeover)
	await get_tree().process_frame
	_check((main.get("_takeover_claim_row") as Control).visible and not (main.get("_recovery_actions_row") as Control).visible, "spectator sees takeover input without opponent action buttons")

	# 5. 标题页显示最近未结束的对局快捷返回卡；进入 finished 后自动清除
	var p1_back := _make_sample_state("battle", 42)
	p1_back["role"] = "p1"
	main.debug_apply_snapshot(p1_back)
	await get_tree().process_frame
	main._leave_room()
	await get_tree().process_frame
	var recent_card := main.get("_recent_match_card") as Control
	var recent_lbl := main.get("_recent_match_label") as Label
	_check(recent_card.visible and recent_lbl.text.find("RBT123") >= 0, "title screen shows recent unfinished match card after leaving active battle")

	# 6. 对手长时间掉线判胜终局展示
	var dc_fin := _make_sample_state("finished", 43)
	dc_fin["role"] = "p1"
	dc_fin["reveal"]["winner"] = "p1"
	dc_fin["reveal"]["finish_reason"] = "opponent_disconnect"
	main.debug_apply_snapshot(dc_fin)
	await get_tree().process_frame
	var rs: Node = main.get("_reveal_stage")
	_check((rs.get("_headline_label") as Label).text.find("掉线") >= 0, "disconnect forfeit finish shows dedicated victory headline")
	main._show_title_menu()
	await get_tree().process_frame
	_check(not recent_card.visible, "finishing a match clears recent unfinished match card")

	# 7. 4001 与 1012 关闭码提示语义修正
	main._on_connection_lost(4001, true)
	_check((main.get("_alert_label") as Label).text.find("其他窗口或设备恢复") >= 0 and not main.get("_playing"), "4001 close code clearly reports seat resumed elsewhere")
	main._on_connection_lost(1012, true)
	_check((main.get("_alert_label") as Label).text.find("重启") >= 0 and main.get("_status_key") == "reconnecting", "1012 close code shows server restart auto-reconnect prompt")

	# 8. 语音连麦短断重连 HUD 与恢复提示
	var voice_rc := _make_sample_state("battle", 44)
	voice_rc["role"] = "p1"
	voice_rc["voice"] = {
		"status": "active", "call_id": "call_rc1", "caller": "p1", "callee": "p2",
		"ring_remaining_ms": 0, "connected_ms": 12000,
		"reconnecting": true, "reconnect_remaining_ms": 9400,
		"muted": {"p1": false, "p2": false}, "notice": {"seq": 2, "kind": "", "actor": ""},
	}
	main.debug_apply_snapshot(voice_rc)
	await get_tree().process_frame
	_check((main.get("_voice_live_label") as Label).text.find("连麦重连中") >= 0, "voice HUD shows reconnecting countdown during short drop grace")

	var voice_ok := _make_sample_state("battle", 45)
	voice_ok["role"] = "p1"
	voice_ok["voice"] = {
		"status": "active", "call_id": "call_rc2", "caller": "p1", "callee": "p2",
		"ring_remaining_ms": 0, "connected_ms": 15000,
		"reconnecting": false, "reconnect_remaining_ms": 0,
		"muted": {"p1": false, "p2": false}, "notice": {"seq": 3, "kind": "reconnected", "actor": "p2"},
	}
	main.debug_apply_snapshot(voice_ok)
	await get_tree().process_frame
	_check((main.get("_voice_overlay") as Control).visible and (main.get("_voice_card_desc") as Label).text.find("自动重连") >= 0, "voice reconnected notice displays automatic recovery toast")

	var voice_hint := _make_sample_state("battle", 46)
	voice_hint["role"] = "p1"
	voice_hint["voice"] = {
		"status": "idle", "call_id": "", "caller": "", "callee": "",
		"ring_remaining_ms": 0, "connected_ms": 0,
		"reconnecting": false, "reconnect_remaining_ms": 0,
		"muted": {"p1": false, "p2": false}, "notice": {"seq": 4, "kind": "resume_hint", "actor": "p2"},
	}
	main.debug_apply_snapshot(voice_hint)
	await get_tree().process_frame
	_check((main.get("_voice_overlay") as Control).visible and (main.get("_voice_card_desc") as Label).text.find("恢复通话") >= 0, "voice resume_hint notice invites players to reconnect voice")

	# 9. 过期凭证自动清理验证
	SaveStore.set_value("net.resume_tokens", {
		"OLD999": {"room": "OLD999", "endpoint": "ws://127.0.0.1:8788/ws", "token": "expired_tok", "expires_at": 1000},
	})
	_check(main._load_resume_token("OLD999", "ws://127.0.0.1:8788/ws") == "", "expired resume token is ignored and purged")

	# 还原 SaveStore 避免污染本地用户数据
	SaveStore.set_value("net.resume_tokens", prev_tokens)
	SaveStore.set_value("net.recent_match", prev_recent)
	main.queue_free()
	await get_tree().process_frame


func _test_connection_validation() -> void:
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	main.set_process(false)
	main.set("_room_code", "ABCD")
	main.set("_playing", true)

	var listener := TCPServer.new()
	_check(listener.listen(0, "127.0.0.1") == OK, "local validation server starts")
	main.get("_connection").connect_endpoint("ws://127.0.0.1:%d/ws" % listener.get_local_port(), main._websocket_url)
	var peer := WebSocketPeer.new()
	var accepted := false
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		if not accepted and listener.is_connection_available():
			accepted = peer.accept_stream(listener.take_connection()) == OK
		if accepted:
			peer.poll()
		main.get("_connection").poll(0.0)
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN and main.get("_connection").state == main.ConnectionType.State.OPEN:
			break
		await get_tree().process_frame
	_check(peer.get_ready_state() == WebSocketPeer.STATE_OPEN, "validation WebSocket opens")
	if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		main.queue_free()
		listener.stop()
		return

	main.get("_connection").idle_seconds = 9.0
	peer.send_text("not json")
	peer.put_packet(PackedByteArray([1, 2, 3]))
	peer.send_text("x".repeat(ProtocolType.MAX_MESSAGE_BYTES + 1))
	await _pump_validation_socket(main, peer)
	_check(main.get("_connection").idle_seconds == 9.0, "invalid/binary/oversized packets do not refresh timeout")

	var welcome := {
		"type": "welcome", "marker": ProtocolType.BUILD, "room": "ABCD",
		"role": "p1", "resume_token": "0123456789abcdef",
		"rules": {"queue_length": 25, "beans_per_color": 5, "prep_duration_ms": 180000, "colors": ProtocolType.COLORS},
	}
	peer.send_text(JSON.stringify(welcome))
	await _pump_validation_socket(main, peer)
	_check(main.get("_has_welcome") and main.get("_connection").idle_seconds == 0.0, "valid welcome activates session")

	# 协议版本不匹配测试
	welcome.marker = "pong-online-v3"
	peer.send_text(JSON.stringify(welcome))
	await _pump_validation_socket(main, peer)
	_check(main.get("_connection").state == main.ConnectionType.State.STOPPED and main.get("_status_key") == "protocol.mismatch", "incompatible marker cleanly stops client")

	main._leave_room()
	_check((main.get("_menu") as Control).visible, "leave returns to title menu")
	main.queue_free()
	peer.close()
	listener.stop()
	await get_tree().process_frame


func _pump_validation_socket(main: Node, peer: WebSocketPeer) -> void:
	for _index: int in 12:
		peer.poll()
		main.get("_connection").poll(0.0)
		await get_tree().process_frame


func _test_clipboard_and_room_copy() -> void:
	_check(WebClipboard.extract_room_code("fq5jz6") == "FQ5JZ6", "extract_room_code normalizes lowercase code")
	_check(WebClipboard.extract_room_code("  ab 12 cd  ") == "AB12CD", "extract_room_code strips spaces and keeps alphanumeric")
	_check(WebClipboard.extract_room_code("http://192.168.31.13:8788/?room=FQ5JZ6") == "FQ5JZ6", "extract_room_code extracts room code from LAN invite URL")
	_check(WebClipboard.extract_room_code("https://game.example/?a=1&ROOM=k9m2p7#top") == "K9M2P7", "extract_room_code handles mixed query params and hash")
	_check(WebClipboard.extract_room_code("ABCDEFGHIJKL") == "ABCDEFGH", "extract_room_code caps length at 8 characters")

	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	main.set_process(false)
	await get_tree().process_frame

	main.set("_room_code", "FQ5JZ6")
	main.debug_apply_snapshot(_make_sample_state("lobby", 71))
	await get_tree().process_frame

	# 点击复制房号应写入纯 6 位房间号（而非完整网址），并反馈“已复制！”
	main._copy_room_invite()
	_check(str(main.get("_last_copied_text")) == "FQ5JZ6", "copy room invite copies exact 6-char room code without URL wrapper")
	_check((main.get("_copy_btn") as Button).text == "已复制！", "copy room button updates to copied feedback when write succeeds")

	# 复制接管口令同样走统一剪贴板链路
	main.set("_active_takeover_code", "9K2M7P")
	main._copy_takeover_code()
	_check(str(main.get("_last_copied_text")) == "9K2M7P", "copy takeover code copies exact 6-char takeover code")
	_check((main.get("_recovery_copy_code_btn") as Button).text == "已复制！", "copy takeover button updates to copied feedback")

	# 首页房间号输入框直接粘贴带 ?room= 的完整链接时，自动清洗为纯房号
	var room_input := main.get("_room_input") as LineEdit
	room_input.text = "http://192.168.31.13:8788/?room=XY89ZT"
	main._on_room_input_changed(room_input.text)
	_check(room_input.text == "XY89ZT", "room input auto-sanitizes pasted invite URL into clean room code")

	main.queue_free()
	await get_tree().process_frame


func _test_localization() -> void:
	_check(I18n.get_locale() == "zh-CN", "single Chinese locale pinned")
	_check(I18n.t("app.title") == "移糖豆大作战", "Chinese game title loaded")


func _test_audio() -> void:
	AudioDirector.unlock_audio()
	var prev_master := bool(TuningStore.get_value("audio.master.muted", false))
	var prev_music := bool(TuningStore.get_value("audio.music.muted", false))
	TuningStore.set_values({"audio.master.muted": false, "audio.music.muted": false}, false)
	_check(AudioDirector.play_music("music.gameplay"), "bundled MP3 BGM plays")
	for cue: String in ["bean.pop", "ui.confirm", "ui.cancel", "rps.reveal", "battle.launch", "replay.kick", "game.victory", "game.defeat", "timer.alarm", "timer.timeout"]:
		_check(AudioDirector.play_cue(cue), "bundled MP3 cue plays: " + cue)
	var streams: Dictionary = AudioDirector.get("_streams")
	_check(streams.get("game.victory") != null and streams.get("game.defeat") != null and streams.get("game.victory") != streams.get("game.defeat") and streams.get("game.defeat") != streams.get("ui.cancel"), "victory and defeat use distinct dedicated SFX assets")
	var music_bus := AudioServer.get_bus_index("Music")
	var master_bus := AudioServer.get_bus_index("Master")
	var sfx_bus := AudioServer.get_bus_index("SFX")
	_check(AudioDirector.get_active_bgm_gain() > 0.0, "BGM gain is positive before muting")
	TuningStore.set_value("audio.music.muted", true, false)
	_check(AudioServer.is_bus_mute(music_bus) and not AudioServer.is_bus_mute(master_bus) and not AudioServer.is_bus_mute(sfx_bus), "muting BGM mutes only Music bus while keeping SFX/Master active")
	_check(is_zero_approx(AudioDirector.get_active_bgm_gain()), "BrowserBgmPlayer effective gain drops to 0 when BGM is muted")
	TuningStore.set_value("audio.music.muted", false, false)
	_check((not AudioServer.is_bus_mute(music_bus)) and AudioDirector.get_active_bgm_gain() > 0.0, "unmuting BGM restores positive effective gain")
	TuningStore.set_value("audio.master.muted", true, false)
	_check(AudioServer.is_bus_mute(master_bus) and is_zero_approx(AudioDirector.get_active_bgm_gain()), "master mute silences Master bus and BrowserBgmPlayer gain")
	TuningStore.set_values({"audio.master.muted": prev_master, "audio.music.muted": prev_music}, false)


func _make_sample_state(phase: String, seq: int) -> Dictionary:
	var q1 := ProtocolType.make_preset_arrangement("rainbow")
	var q2 := ProtocolType.make_preset_arrangement("grouped")
	var base := {
		"type": "state", "marker": ProtocolType.BUILD, "room": "ABCD",
		"seq": seq, "match_number": 1, "phase": phase, "both_connected": true,
		"players": {
			"p1": {"connected": true, "occupied": true, "name": "甜豆小红", "lobby_ready": true, "arrangement_locked": phase != "prep", "arrangement_edits": 3, "rps_picked": true, "rematch_ready": false},
			"p2": {"connected": true, "occupied": true, "name": "糖果大蓝", "lobby_ready": true, "arrangement_locked": phase != "prep", "arrangement_edits": 5, "rps_picked": false, "rematch_ready": false},
		},
		"spectators": 0,
		"event": {"seq": seq, "kind": "test", "actor": "p1"},
		"voice": {
			"status": "idle", "call_id": "", "caller": "", "callee": "",
			"ring_remaining_ms": 0, "connected_ms": 0,
			"muted": {"p1": false, "p2": false}, "notice": {"seq": 0, "kind": "", "actor": ""},
		},
	}
	if phase == "prep":
		base["prep"] = {"remaining_ms": 142000, "duration_ms": 180000, "your_queue": q1, "your_locked": false}
	elif phase == "rps":
		base["rps"] = {"round": 1, "your_choice": "rock", "remaining_ms": 8000, "duration_ms": 10000, "timer_paused": false, "reveal": null}
	elif phase == "battle":
		base["battle"] = {
			"first_turn": "p1", "current_turn": "p1", "turn_number": 3,
			"turn_remaining_ms": 42000, "turn_duration_ms": 60000, "turn_timer_paused": false,
			"your_initial_queue": q1,
			"your_queue": q1.slice(4),
			"your_remaining": 21,
			"your_attacks": [{"turn": 1, "color": "blue"}],
			"your_incoming": [
				{
					"turn": 2, "attacker": "p2", "hit": true, "hit_index": 3,
					"removed_count": 4, "removed_beans": q1.slice(0, 4), "remaining_count": 21,
					"before_queue": q1,
				},
			],
			"turn_timeline": [{"turn": 1, "attacker": "p1"}, {"turn": 2, "attacker": "p2"}],
		}
	elif phase == "finished":
		base["reveal"] = {
			"winner": "p1", "first_turn": "p1",
			"initial_queues": {"p1": q1, "p2": q2},
			"final_queues": {"p1": ["yellow", "brown"], "p2": []},
			"battle_log": [
				{"turn": 1, "attacker": "p1", "target": "p2", "color": "brown", "hit": true, "hit_index": 20, "kicked_count": 21, "kicked_beans": q2.slice(0, 21), "target_remaining": 4},
				{"turn": 2, "attacker": "p2", "target": "p1", "color": "yellow", "hit": true, "hit_index": 3, "kicked_count": 4, "kicked_beans": q1.slice(0, 4), "target_remaining": 21},
				{"turn": 3, "attacker": "p1", "target": "p2", "color": "brown", "hit": true, "hit_index": 3, "kicked_count": 4, "kicked_beans": q2.slice(21, 25), "target_remaining": 0},
			],
			"stats": {
				"total_turns": 3,
				"p1": {"attacks": 2, "hits": 2, "misses": 0, "kicked_total": 25, "max_kick": 21, "remaining": 21},
				"p2": {"attacks": 1, "hits": 1, "misses": 0, "kicked_total": 4, "max_kick": 4, "remaining": 0},
			},
		}
	return base


func _check(condition: bool, context: String) -> void:
	_checks += 1
	if not condition and context not in _failures:
		_failures.append(context)
