class_name RevealStage
extends VBoxContainer

signal rematch_toggled(ready: bool)
signal leave_requested

const CandySlotType := preload("res://scripts/game/candy_slot.gd")

var _top_card: PanelContainer
var _headline_label: Label
var _stats_label: Label
var _step_banner: PanelContainer
var _step_label: Label
var _p1_title: Label
var _p2_title: Label
var _p1_rem_label: Label
var _p2_rem_label: Label
var _p1_slots: Array[CandySlot] = []
var _p2_slots: Array[CandySlot] = []
var _queues_scroll: ScrollContainer
var _queues_box: BoxContainer
var _p1_card: PanelContainer
var _p2_card: PanelContainer
var _footer_box: BoxContainer
var _replay_row: HFlowContainer
var _footer_spacer: Control
var _rematch_row: HBoxContainer
var _play_pause_btn: Button
var _step_progress_label: Label
var _rematch_btn: Button
var _rematch_status_label: Label
var _portrait := false

var _reveal_data: Dictionary = {}
var _player_names := {"p1": "玩家 1", "p2": "玩家 2"}
var _my_role := "p1"
var _my_rematch_ready := false
var _match_key := -1

# 复盘播放器状态：step_index = 0 表示开局初始排布；1..N 表示已执行到第 step_index 回合
# phase = "preview"（高亮即将被踢走的糖豆） -> "shifted"（踢走并前移补位）
var _step_index := 0
var _showing_kick_highlight := false
var _auto_playing := true
var _step_timer := 0.0
var _sim_p1: Array[String] = []
var _sim_p2: Array[String] = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_build_ui()


func _build_ui() -> void:
	# 顶部胜利欢庆与战绩卡
	_top_card = PanelContainer.new()
	_top_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff6cc"), CandyTheme.COLOR_INK, 18, 3, 10, 4))
	add_child(_top_card)

	var top_vbox := VBoxContainer.new()
	top_vbox.add_theme_constant_override("separation", 3)
	_top_card.add_child(top_vbox)

	_headline_label = CandyTheme.make_label("终局大揭晓！", 24, CandyTheme.COLOR_INK, CandyTheme.FONT_TITLE_PATH)
	_headline_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_headline_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top_vbox.add_child(_headline_label)

	_stats_label = CandyTheme.make_label("", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top_vbox.add_child(_stats_label)

	# 逐回合复盘解说横幅
	_step_banner = PanelContainer.new()
	_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e8f3ff"), CandyTheme.COLOR_SKY, 14, 2, 8, 2))
	add_child(_step_banner)
	_step_label = CandyTheme.make_label("正在准备逐回合踢豆补位复盘…", 15, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	_step_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_step_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_step_banner.add_child(_step_label)

	# 中央双人完整 25 颗糖豆真实队列复盘舞台
	_queues_scroll = ScrollContainer.new()
	_queues_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_queues_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_queues_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_queues_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_queues_scroll)

	_queues_box = BoxContainer.new()
	_queues_box.vertical = false
	_queues_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_queues_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_queues_box.add_theme_constant_override("separation", 12)
	_queues_scroll.add_child(_queues_box)

	var p1_built := _build_queue_card("玩家 1 的队列")
	_p1_card = p1_built.card
	_p1_title = p1_built.title
	_p1_rem_label = p1_built.rem
	_p1_slots = p1_built.slots
	_queues_box.add_child(_p1_card)

	var p2_built := _build_queue_card("玩家 2 的队列")
	_p2_card = p2_built.card
	_p2_title = p2_built.title
	_p2_rem_label = p2_built.rem
	_p2_slots = p2_built.slots
	_queues_box.add_child(_p2_card)

	# 底部复盘控制 + 再来一局栏
	_footer_box = BoxContainer.new()
	_footer_box.vertical = false
	_footer_box.add_theme_constant_override("separation", 8)
	add_child(_footer_box)

	_replay_row = HFlowContainer.new()
	_replay_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_row.add_theme_constant_override("h_separation", 6)
	_replay_row.add_theme_constant_override("v_separation", 6)
	_footer_box.add_child(_replay_row)

	var controls := [
		["回到开局", func() -> void: _jump_to_step(0, false)],
		["上一回合", func() -> void: _step_backward()],
		["下一回合", func() -> void: _step_forward_manual()],
		["直达终局", func() -> void: _jump_to_step(_total_turns(), false)],
	]
	for item: Array in controls:
		var btn := Button.new()
		btn.text = str(item[0])
		CandyTheme.style_button(btn, Color("fff3e0"), CandyTheme.COLOR_INK, 13, 12, 12, 8)
		btn.pressed.connect(item[1] as Callable)
		_replay_row.add_child(btn)

	_play_pause_btn = Button.new()
	_play_pause_btn.text = "暂停复盘"
	CandyTheme.style_button(_play_pause_btn, Color("e6f3ff"), CandyTheme.COLOR_INK, 13, 12, 14, 8)
	_play_pause_btn.pressed.connect(_toggle_auto_play)
	_replay_row.add_child(_play_pause_btn)

	_step_progress_label = CandyTheme.make_label("0 / 0", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	_step_progress_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_replay_row.add_child(_step_progress_label)

	_footer_spacer = Control.new()
	_footer_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_spacer.visible = false
	_footer_box.add_child(_footer_spacer)

	_rematch_row = HBoxContainer.new()
	_rematch_row.add_theme_constant_override("separation", 8)
	_footer_box.add_child(_rematch_row)

	_rematch_status_label = CandyTheme.make_label("", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	_rematch_status_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_rematch_row.add_child(_rematch_status_label)

	_rematch_btn = Button.new()
	_rematch_btn.name = "RematchButton"
	_rematch_btn.text = "再来一局"
	_rematch_btn.custom_minimum_size = Vector2(150.0, 44.0)
	CandyTheme.style_button(_rematch_btn, CandyTheme.COLOR_MINT, Color.WHITE, 16, 14, 18, 8)
	_rematch_btn.pressed.connect(func() -> void:
		AudioDirector.unlock_audio()
		AudioDirector.play_cue("ui.confirm")
		rematch_toggled.emit(not _my_rematch_ready)
	)
	_rematch_row.add_child(_rematch_btn)

	var leave_btn := Button.new()
	leave_btn.text = "返回大厅"
	CandyTheme.style_button(leave_btn, Color("ffe9e9"), CandyTheme.COLOR_INK, 14, 14, 14, 8)
	leave_btn.pressed.connect(func() -> void:
		AudioDirector.play_cue("ui.cancel")
		leave_requested.emit()
	)
	_rematch_row.add_child(leave_btn)


func set_portrait_layout(portrait: bool) -> void:
	_portrait = portrait
	add_theme_constant_override("separation", 6 if portrait else 8)
	_headline_label.add_theme_font_size_override("font_size", 17 if portrait else 24)
	_stats_label.add_theme_font_size_override("font_size", 11 if portrait else 13)
	_step_label.add_theme_font_size_override("font_size", 13 if portrait else 15)
	_queues_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if portrait else ScrollContainer.SCROLL_MODE_DISABLED
	_queues_box.vertical = portrait
	_queues_box.add_theme_constant_override("separation", 8 if portrait else 12)
	_p1_card.custom_minimum_size.y = 264.0 if portrait else 0.0
	_p2_card.custom_minimum_size.y = 264.0 if portrait else 0.0
	_p1_title.add_theme_font_size_override("font_size", 14 if portrait else 16)
	_p2_title.add_theme_font_size_override("font_size", 14 if portrait else 16)
	_footer_box.vertical = portrait
	_footer_box.add_theme_constant_override("separation", 6 if portrait else 8)
	_replay_row.alignment = FlowContainer.ALIGNMENT_CENTER if portrait else FlowContainer.ALIGNMENT_BEGIN
	_rematch_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if portrait else TextServer.AUTOWRAP_OFF
	_rematch_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_rematch_btn.custom_minimum_size = Vector2(126.0, 42.0) if portrait else Vector2(150.0, 44.0)
	for slot: CandySlot in _p1_slots + _p2_slots:
		slot.set_mobile_compact(portrait)


func _build_queue_card(default_name: String) -> Dictionary:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 18, 3, 10, 4))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)

	var head := HBoxContainer.new()
	vbox.add_child(head)
	var title := CandyTheme.make_label(default_name, 16, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var rem := CandyTheme.make_label("剩余 25 / 25", 14, CandyTheme.COLOR_MINT, CandyTheme.FONT_BOLD_PATH)
	head.add_child(rem)

	var grid := GridContainer.new()
	grid.columns = 5
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(grid)

	var slots: Array[CandySlot] = []
	for i: int in TangdouProtocol.QUEUE_LENGTH:
		var slot: CandySlot = CandySlotType.new(i, true)
		slots.append(slot)
		grid.add_child(slot)

	return {"card": card, "title": title, "rem": rem, "slots": slots}


func apply_state(snapshot: Dictionary, my_role: String) -> void:
	_my_role = my_role
	var reveal: Dictionary = snapshot.get("reveal", {})
	var players: Dictionary = snapshot.get("players", {})
	_player_names["p1"] = CandyTheme.clean_name(str(players.get("p1", {}).get("name", "玩家 1")), "玩家 1")
	_player_names["p2"] = CandyTheme.clean_name(str(players.get("p2", {}).get("name", "玩家 2")), "玩家 2")

	var winner := str(reveal.get("winner", "p1"))
	var finish_reason := str(reveal.get("finish_reason", "cleared"))
	var winner_name := str(_player_names.get(winner, winner))
	if finish_reason == "opponent_disconnect":
		if my_role == "spectator":
			_headline_label.text = "对局结束！对手长时间掉线，%s 判胜！" % winner_name
			_top_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff6cc"), CandyTheme.COLOR_INK, 18, 3, 10, 4))
		elif winner == my_role:
			_headline_label.text = "对手长时间掉线，已判你获胜！"
			_top_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff3b8"), CandyTheme.COLOR_GOLD_DARK, 18, 3, 10, 4))
		else:
			_headline_label.text = "你因长时间掉线未重连，本局已判负"
			_top_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("eef0ff"), CandyTheme.COLOR_LAVENDER, 18, 3, 10, 4))
	elif my_role == "spectator":
		_headline_label.text = "对局揭晓！%s 率先清空对手全部 25 颗糖豆获胜！" % winner_name
		_top_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff6cc"), CandyTheme.COLOR_INK, 18, 3, 10, 4))
	elif winner == my_role:
		_headline_label.text = "大获全胜！你率先清空了对手全部 25 颗糖豆！"
		_top_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff3b8"), CandyTheme.COLOR_GOLD_DARK, 18, 3, 10, 4))
	else:
		_headline_label.text = "惜败一局！%s 率先清空了你的 25 颗糖豆" % winner_name
		_top_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("eef0ff"), CandyTheme.COLOR_LAVENDER, 18, 3, 10, 4))

	var stats: Dictionary = reveal.get("stats", {})
	var s1: Dictionary = stats.get("p1", {})
	var s2: Dictionary = stats.get("p2", {})
	var t1 := int(s1.get("timeouts", 0))
	var t2 := int(s2.get("timeouts", 0))
	var p1_extra := (" · 超时 %d" % t1) if t1 > 0 else ""
	var p2_extra := (" · 超时 %d" % t2) if t2 > 0 else ""
	_stats_label.text = "共 %d 回合  |  %s：命中 %d / 空招 %d%s · 最大单次 %d 颗（剩 %d 颗）  |  %s：命中 %d / 空招 %d%s · 最大单次 %d 颗（剩 %d 颗）" % [
		int(stats.get("total_turns", 0)),
		_player_names["p1"], int(s1.get("hits", 0)), int(s1.get("misses", 0)), p1_extra, int(s1.get("max_kick", 0)), int(s1.get("remaining", 0)),
		_player_names["p2"], int(s2.get("hits", 0)), int(s2.get("misses", 0)), p2_extra, int(s2.get("max_kick", 0)), int(s2.get("remaining", 0)),
	]

	_p1_title.text = "%s%s 的真实糖豆队列" % [_player_names["p1"], "（你）" if my_role == "p1" else ""]
	_p2_title.text = "%s%s 的真实糖豆队列" % [_player_names["p2"], "（你）" if my_role == "p2" else ""]

	# 再来一局状态
	var p1_ready := bool(players.get("p1", {}).get("rematch_ready", false))
	var p2_ready := bool(players.get("p2", {}).get("rematch_ready", false))
	_rematch_status_label.text = "再来一局：%s %s · %s %s" % [
		_player_names["p1"], "已就绪" if p1_ready else "未准备",
		_player_names["p2"], "已就绪" if p2_ready else "未准备",
	]
	if my_role == "spectator":
		_rematch_btn.visible = false
	else:
		_rematch_btn.visible = true
		_my_rematch_ready = bool(players.get(my_role, {}).get("rematch_ready", false))
		_rematch_btn.text = "取消再来一局" if _my_rematch_ready else "再来一局"
		CandyTheme.style_button(_rematch_btn, CandyTheme.COLOR_GOLD if _my_rematch_ready else CandyTheme.COLOR_MINT, CandyTheme.COLOR_INK if _my_rematch_ready else Color.WHITE, 16, 14, 18, 8)

	var match_num := int(snapshot.get("match_number", 0))
	if match_num != _match_key or _reveal_data.is_empty():
		_match_key = match_num
		_reveal_data = reveal.duplicate(true)
		_auto_playing = true
		_jump_to_step(0, false)
		# 预留约 1.9 秒先让胜利/失败音效完整播放，再开始逐回合踢豆复盘
		_step_timer = -0.95
		AudioDirector.play_cue("game.victory" if (my_role == "spectator" or winner == my_role) else "game.defeat")


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not visible:
		_match_key = -1
		_reveal_data.clear()
		_auto_playing = false


func _process(delta: float) -> void:
	if not visible or not _auto_playing or _reveal_data.is_empty():
		return
	var speed := clampf(float(TuningStore.get_value("presentation.replay_speed", 1.0)), 0.5, 2.5)
	_step_timer += delta * speed
	var interval := 0.85 if _showing_kick_highlight else 0.95
	if _step_timer < interval:
		return
	_step_timer = 0.0
	var total := _total_turns()
	if _step_index >= total and not _showing_kick_highlight:
		_auto_playing = false
		_refresh_controls()
		return
	if not _showing_kick_highlight:
		# 先高亮本回合被踢走的糖豆（队底到第一颗目标色）
		_showing_kick_highlight = true
		_render_current_frame()
		var log_arr: Array = _reveal_data.get("battle_log", [])
		var is_to := _step_index < log_arr.size() and bool((log_arr[_step_index] as Dictionary).get("timed_out", false))
		AudioDirector.play_cue("timer.timeout" if is_to else "replay.kick", 1.0)
	else:
		# 执行踢豆并前移补位，进入下一个已结算步
		_showing_kick_highlight = false
		_jump_to_step(mini(total, _step_index + 1), false)


func _total_turns() -> int:
	var log_arr: Array = _reveal_data.get("battle_log", [])
	return log_arr.size()


func _jump_to_step(target_step: int, highlight_next: bool) -> void:
	_step_index = clampi(target_step, 0, _total_turns())
	_showing_kick_highlight = highlight_next and (_step_index < _total_turns())
	_step_timer = 0.0
	_rebuild_queues_at(_step_index)
	_render_current_frame()
	_refresh_controls()


func _step_forward_manual() -> void:
	_auto_playing = false
	var total := _total_turns()
	if _step_index >= total:
		_refresh_controls()
		return
	if not _showing_kick_highlight:
		_showing_kick_highlight = true
		_render_current_frame()
		var log_arr: Array = _reveal_data.get("battle_log", [])
		var is_to := _step_index < log_arr.size() and bool((log_arr[_step_index] as Dictionary).get("timed_out", false))
		AudioDirector.play_cue("timer.timeout" if is_to else "replay.kick", 1.05)
	else:
		_jump_to_step(_step_index + 1, false)
	_refresh_controls()


func _step_backward() -> void:
	_auto_playing = false
	if _showing_kick_highlight:
		_showing_kick_highlight = false
		_render_current_frame()
	elif _step_index > 0:
		_jump_to_step(_step_index - 1, false)
	_refresh_controls()


func _toggle_auto_play() -> void:
	if _step_index >= _total_turns() and not _showing_kick_highlight:
		_jump_to_step(0, false)
		_auto_playing = true
	else:
		_auto_playing = not _auto_playing
	_step_timer = 0.0
	_refresh_controls()


func _refresh_controls() -> void:
	_play_pause_btn.text = "暂停复盘" if _auto_playing else "自动播放复盘"
	_step_progress_label.text = "复盘进度 %d / %d 回合" % [_step_index, _total_turns()]


func _rebuild_queues_at(step: int) -> void:
	_sim_p1.clear()
	_sim_p2.clear()
	var init_q: Dictionary = _reveal_data.get("initial_queues", {})
	for item: Variant in init_q.get("p1", []):
		_sim_p1.append(str(item))
	for item: Variant in init_q.get("p2", []):
		_sim_p2.append(str(item))
	var log_arr: Array = _reveal_data.get("battle_log", [])
	for i: int in mini(step, log_arr.size()):
		var entry: Dictionary = log_arr[i]
		if bool(entry.get("timed_out", false)) or str(entry.get("color", "")).is_empty():
			continue
		var target := str(entry.get("target", "p2"))
		var color := str(entry.get("color", "red"))
		if target == "p1":
			var res := TangdouProtocol.apply_kick_from_bottom(_sim_p1, color)
			_sim_p1.clear()
			for item: Variant in res.remaining:
				_sim_p1.append(str(item))
		else:
			var res := TangdouProtocol.apply_kick_from_bottom(_sim_p2, color)
			_sim_p2.clear()
			for item: Variant in res.remaining:
				_sim_p2.append(str(item))


func _render_current_frame() -> void:
	var log_arr: Array = _reveal_data.get("battle_log", [])
	var highlight_target := ""
	var highlight_hit_idx := -1

	if _showing_kick_highlight and _step_index < log_arr.size():
		var pending: Dictionary = log_arr[_step_index]
		var attacker := str(pending.get("attacker", "p1"))
		highlight_target = str(pending.get("target", "p2"))
		var is_timeout := bool(pending.get("timed_out", false)) or str(pending.get("color", "")).is_empty()
		var color := str(pending.get("color", "red"))
		var cname := str(CandyTheme.BEAN_META.get(color, {}).get("name", color))
		var hit := bool(pending.get("hit", false))
		highlight_hit_idx = int(pending.get("hit_index", -1))
		var kicked_cnt := int(pending.get("kicked_count", 0))
		if is_timeout:
			_step_label.text = "第 %d 回合 · %s 思考超过 60 秒，自动放弃本回合操作（踢走 0 颗）！" % [
				int(pending.get("turn", _step_index + 1)), _player_names[attacker]
			]
			_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("f4efe8"), CandyTheme.COLOR_GOLD_DARK, 14, 2, 8, 2))
		elif hit:
			_step_label.text = "第 %d 回合 · %s 暗选「%s」 -> 击中 %s 队底起第 #%d 颗！连同前方共踢走 %d 颗！" % [
				int(pending.get("turn", _step_index + 1)), _player_names[attacker], cname, _player_names[highlight_target], highlight_hit_idx + 1, kicked_cnt
			]
			_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffe8e6"), CandyTheme.COLOR_CORAL, 14, 3, 8, 2))
		else:
			_step_label.text = "第 %d 回合 · %s 暗选「%s」 -> %s 队列中已无该颜色，本次攻击落空（踢走 0 颗）！" % [
				int(pending.get("turn", _step_index + 1)), _player_names[attacker], cname, _player_names[highlight_target]
			]
			_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("f4efe8"), CandyTheme.COLOR_WARM_BORDER, 14, 2, 8, 2))
	elif _step_index == 0:
			var first_side := str(_reveal_data.get("first_turn", "p1"))
			var fin_reason := str(_reveal_data.get("finish_reason", "cleared"))
			if fin_reason == "opponent_disconnect" and first_side.is_empty():
				_step_label.text = "本局因对手长时间掉线判胜结束，双方 25 颗秘密糖豆排布已完整揭晓！"
			else:
				_step_label.text = "开局全景揭晓：双方 25 颗初始排布完全公开！（由 %s 猜拳赢得先手）" % _player_names.get(first_side, first_side)
			_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e8f3ff"), CandyTheme.COLOR_SKY, 14, 2, 8, 2))
	else:
		var done: Dictionary = log_arr[_step_index - 1]
		var attacker := str(done.get("attacker", "p1"))
		var target := str(done.get("target", "p2"))
		var is_timeout := bool(done.get("timed_out", false)) or str(done.get("color", "")).is_empty()
		var color := str(done.get("color", "red"))
		var cname := str(CandyTheme.BEAN_META.get(color, {}).get("name", color))
		if is_timeout:
			_step_label.text = "第 %d 回合结算：%s 超时放弃操作，%s 队列保持 %d 颗不变" % [
				int(done.get("turn", _step_index)), _player_names[attacker], _player_names[target], int(done.get("target_remaining", 0))
			]
			_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("f4efe8"), CandyTheme.COLOR_GOLD_DARK, 14, 2, 8, 2))
		elif bool(done.get("hit", false)):
			_step_label.text = "第 %d 回合结算：%s 暗选「%s」踢走 %d 颗，后方糖豆前移补位！%s 剩余 %d 颗" % [
				int(done.get("turn", _step_index)), _player_names[attacker], cname, int(done.get("kicked_count", 0)), _player_names[target], int(done.get("target_remaining", 0))
			]
			_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6faee"), CandyTheme.COLOR_MINT, 14, 2, 8, 2))
		else:
			_step_label.text = "第 %d 回合结算：%s 暗选「%s」落空，%s 队列保持 %d 颗不变" % [
				int(done.get("turn", _step_index)), _player_names[attacker], cname, _player_names[target], int(done.get("target_remaining", 0))
			]
			_step_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("f4efe8"), CandyTheme.COLOR_WARM_BORDER, 14, 2, 8, 2))

	_paint_queue(_p1_slots, _sim_p1, _p1_rem_label, highlight_target == "p1", highlight_hit_idx)
	_paint_queue(_p2_slots, _sim_p2, _p2_rem_label, highlight_target == "p2", highlight_hit_idx)


func _paint_queue(slots: Array[CandySlot], queue: Array[String], rem_label: Label, is_highlighted_target: bool, hit_idx: int) -> void:
	rem_label.text = "已清空！" if queue.is_empty() else "剩余 %d / 25" % queue.size()
	rem_label.add_theme_color_override("font_color", CandyTheme.COLOR_CORAL if queue.is_empty() else CandyTheme.COLOR_MINT)
	for i: int in slots.size():
		var slot: CandySlot = slots[i]
		if i < queue.size():
			var tag := "底" if i == 0 else ("尾" if i == queue.size() - 1 else "")
			slot.configure(i, queue[i], false, tag)
			if is_highlighted_target and hit_idx >= 0:
				if i == hit_idx:
					slot.set_highlight_mode("target")
					slot.play_pop_anim()
				elif i < hit_idx:
					slot.set_highlight_mode("kicked")
				else:
					slot.set_highlight_mode("normal")
			else:
				slot.set_highlight_mode("normal")
		else:
			slot.configure(i, "", false, "")
			slot.set_highlight_mode("empty")
