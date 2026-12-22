class_name RpsStage
extends VBoxContainer

signal rps_picked(choice: String)

const DEFAULT_RPS_DURATION_SEC := 10.0
const ALARM_THRESHOLD_SEC := 3

var _round_label: Label
var _subtitle_label: Label
var _timer_pill: PanelContainer
var _timer_caption: Label
var _timer_label: Label
var _left_name: Label
var _right_name: Label
var _left_icon: TextureRect
var _right_icon: TextureRect
var _left_status: Label
var _right_status: Label
var _left_card: PanelContainer
var _right_card: PanelContainer
var _arena: HBoxContainer
var _vs_badge: PanelContainer
var _vs_lbl: Label
var _left_icon_stage: Control
var _right_icon_stage: Control
var _result_banner: PanelContainer
var _result_label: Label
var _choice_buttons: Dictionary = {}
var _choice_icons: Dictionary = {}
var _choice_labels: Dictionary = {}
var _choice_row: HBoxContainer
var _last_reveal_key := ""
var _pulse_time := 0.0
var _portrait := false
var _last_match_number := -1
var _rps_remaining_sec := DEFAULT_RPS_DURATION_SEC
var _rps_duration_sec := DEFAULT_RPS_DURATION_SEC
var _rps_timer_paused := false
var _in_reveal := false
var _reveal_timed_out := false
var _need_my_pick := false
var _alarm_round_key := ""
var _last_alarm_second := ALARM_THRESHOLD_SEC + 1
var _last_rendered_timer_sec := -1
var _last_rendered_timer_mode := ""


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 12)
	_build_ui()


func _build_ui() -> void:
	# 顶部标题卡
	var header := VBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 4)
	add_child(header)

	_round_label = CandyTheme.make_label("石头剪刀布 · 第 1 轮 · 决定先手", 30, CandyTheme.COLOR_INK, CandyTheme.FONT_TITLE_PATH)
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(_round_label)

	_subtitle_label = CandyTheme.make_label("限时 10 秒出拳：胜者先手攻击，超时未操作自动判负，平局自动重赛！", 15, CandyTheme.COLOR_MUTED, CandyTheme.FONT_MEDIUM_PATH)
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(_subtitle_label)

	# 10 秒猜拳操作倒计时胶囊（最后 3 秒变红脉冲并鸣响警报）
	_timer_pill = PanelContainer.new()
	_timer_pill.name = "RpsTimerPill"
	_timer_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("fff0b8"), CandyTheme.COLOR_INK, 14, 5))
	header.add_child(_timer_pill)
	var timer_h := HBoxContainer.new()
	timer_h.alignment = BoxContainer.ALIGNMENT_CENTER
	timer_h.add_theme_constant_override("separation", 8)
	_timer_pill.add_child(timer_h)
	_timer_caption = CandyTheme.make_label("出拳计时", 14, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	timer_h.add_child(_timer_caption)
	_timer_label = CandyTheme.make_label("00:10", 24, CandyTheme.COLOR_INK, CandyTheme.FONT_SCORE_PATH)
	timer_h.add_child(_timer_label)

	# 中央双人出拳对决台
	_arena = HBoxContainer.new()
	_arena.alignment = BoxContainer.ALIGNMENT_CENTER
	_arena.add_theme_constant_override("separation", 28)
	add_child(_arena)

	var left_built := _build_duel_card("你", Color("fff7e0"))
	_left_card = left_built.card
	_left_name = left_built.name
	_left_icon_stage = left_built.stage
	_left_icon = left_built.icon
	_left_status = left_built.status
	_arena.add_child(_left_card)

	_vs_badge = PanelContainer.new()
	_vs_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_vs_badge.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 999, 3, 14, 4))
	_vs_lbl = CandyTheme.make_label("VS", 28, CandyTheme.COLOR_INK, CandyTheme.FONT_SCORE_PATH)
	_vs_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vs_badge.add_child(_vs_lbl)
	_arena.add_child(_vs_badge)

	var right_built := _build_duel_card("对手", Color("f3ecff"))
	_right_card = right_built.card
	_right_name = right_built.name
	_right_icon_stage = right_built.stage
	_right_icon = right_built.icon
	_right_status = right_built.status
	_arena.add_child(_right_card)

	# 揭晓横幅
	_result_banner = PanelContainer.new()
	_result_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6faee"), CandyTheme.COLOR_MINT, 16, 3, 12, 3))
	_result_label = CandyTheme.make_label("请选择下方手势出拳！", 18, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_result_banner.add_child(_result_label)
	add_child(_result_banner)

	# 下方三个大号卡通手势按钮
	_choice_row = HBoxContainer.new()
	_choice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_choice_row.add_theme_constant_override("separation", 22)
	add_child(_choice_row)

	for choice: String in ["rock", "scissors", "paper"]:
		var meta: Dictionary = CandyTheme.RPS_META[choice]
		var btn := Button.new()
		btn.name = "RpsBtn_" + choice
		btn.custom_minimum_size = Vector2(180.0, 114.0)
		CandyTheme.style_button(btn, meta.bg as Color, CandyTheme.COLOR_INK, 18, 20, 12, 10)
		var inner := VBoxContainer.new()
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		inner.add_theme_constant_override("separation", 4)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(inner)
		var pic := CandyTheme.make_texture_rect(CandyTheme.get_rps_tex(choice), Vector2(72.0, 72.0))
		pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		inner.add_child(pic)
		_choice_icons[choice] = pic
		var lbl := CandyTheme.make_label(str(meta.name), 20, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inner.add_child(lbl)
		_choice_labels[choice] = lbl
		btn.pressed.connect(func() -> void:
			AudioDirector.unlock_audio()
			AudioDirector.play_cue("ui.confirm")
			rps_picked.emit(choice)
		)
		_choice_buttons[choice] = btn
		_choice_row.add_child(btn)


func _build_duel_card(default_title: String, bg: Color) -> Dictionary:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(270.0, 206.0)
	card.add_theme_stylebox_override("panel", CandyTheme.make_panel(bg, CandyTheme.COLOR_INK, 22, 3, 16, 6))
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var name_lbl := CandyTheme.make_label(default_title, 18, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(name_lbl)

	var icon_stage := Control.new()
	icon_stage.custom_minimum_size = Vector2(120.0, 120.0)
	icon_stage.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon_stage)

	var icon := CandyTheme.make_texture_rect(CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY), Vector2(110.0, 110.0))
	icon.size = Vector2(110.0, 110.0)
	icon.position = Vector2(5.0, 5.0)
	icon_stage.add_child(icon)

	var status_lbl := CandyTheme.make_label("思考出拳中…", 15, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status_lbl)

	return {"card": card, "name": name_lbl, "stage": icon_stage, "icon": icon, "status": status_lbl}


func set_portrait_layout(portrait: bool) -> void:
	_portrait = portrait
	add_theme_constant_override("separation", 12 if portrait else 12)
	_round_label.add_theme_font_size_override("font_size", 22 if portrait else 30)
	_subtitle_label.add_theme_font_size_override("font_size", 13 if portrait else 15)
	_timer_caption.add_theme_font_size_override("font_size", 12 if portrait else 14)
	_timer_label.add_theme_font_size_override("font_size", 20 if portrait else 24)
	_arena.add_theme_constant_override("separation", 10 if portrait else 28)
	var card_min := Vector2(204.0, 198.0) if portrait else Vector2(270.0, 206.0)
	_left_card.custom_minimum_size = card_min
	_right_card.custom_minimum_size = card_min
	var stage_sz := Vector2(94.0, 94.0) if portrait else Vector2(120.0, 120.0)
	var icon_sz := Vector2(86.0, 86.0) if portrait else Vector2(110.0, 110.0)
	_left_icon_stage.custom_minimum_size = stage_sz
	_right_icon_stage.custom_minimum_size = stage_sz
	_left_icon.custom_minimum_size = icon_sz
	_left_icon.size = icon_sz
	_right_icon.custom_minimum_size = icon_sz
	_right_icon.size = icon_sz
	_vs_badge.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 999, 3, 9 if portrait else 14, 3 if portrait else 4))
	_vs_lbl.add_theme_font_size_override("font_size", 20 if portrait else 28)
	_result_banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_SHRINK_CENTER
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if portrait else TextServer.AUTOWRAP_OFF
	_result_label.add_theme_font_size_override("font_size", 15 if portrait else 18)
	_choice_row.add_theme_constant_override("separation", 10 if portrait else 22)
	for choice: String in _choice_buttons:
		var btn: Button = _choice_buttons[choice]
		btn.custom_minimum_size = Vector2(150.0, 112.0) if portrait else Vector2(180.0, 114.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
		(_choice_icons[choice] as TextureRect).custom_minimum_size = Vector2(56.0, 56.0) if portrait else Vector2(72.0, 72.0)
		(_choice_labels[choice] as Label).add_theme_font_size_override("font_size", 17 if portrait else 20)
	_last_rendered_timer_mode = ""
	_refresh_rps_timer(false)


func _process(delta: float) -> void:
	if not visible:
		return
	if (not _in_reveal) and (not _rps_timer_paused) and _rps_remaining_sec > 0.0:
		_rps_remaining_sec = maxf(0.0, _rps_remaining_sec - delta)
		_refresh_rps_timer(true)
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	_pulse_time += delta * 4.5
	var bob := sin(_pulse_time) * 4.0
	_left_icon.position.y = 5.0 + bob
	_right_icon.position.y = 5.0 - bob


func apply_state(snapshot: Dictionary, my_role: String) -> void:
	var match_num := int(snapshot.get("match_number", 1))
	if match_num != _last_match_number:
		_last_match_number = match_num
		_last_reveal_key = ""
		_alarm_round_key = ""
		_last_alarm_second = ALARM_THRESHOLD_SEC + 1
		_last_rendered_timer_sec = -1
		_last_rendered_timer_mode = ""

	var rps: Dictionary = snapshot.get("rps", {})
	var players: Dictionary = snapshot.get("players", {})
	var round_num := int(rps.get("round", 1))
	var both_connected := bool(snapshot.get("both_connected", false))
	var is_spectator := (my_role == "spectator")
	var left_side := "p1" if (is_spectator or my_role == "p1") else "p2"
	var right_side := "p2" if left_side == "p1" else "p1"

	var left_seat: Dictionary = players.get(left_side, {})
	var right_seat: Dictionary = players.get(right_side, {})
	var left_title := CandyTheme.clean_name(str(left_seat.get("name", "玩家 1")), "玩家 1")
	var right_title := CandyTheme.clean_name(str(right_seat.get("name", "玩家 2")), "玩家 2")
	_left_name.text = ("%s（你）" % left_title) if not is_spectator else left_title
	_right_name.text = right_title

	_round_label.text = "石头剪刀布 · 第 %d 轮 · 决定先手" % round_num

	var reveal: Variant = rps.get("reveal", null)
	var my_choice := str(rps.get("your_choice", ""))

	# 同步服务器权威 10 秒倒计时，每一轮猜拳自动重置最后 3 秒警报
	var round_key := "%d:%d" % [match_num, round_num]
	if round_key != _alarm_round_key:
		_alarm_round_key = round_key
		_last_alarm_second = ALARM_THRESHOLD_SEC + 1
		_last_rendered_timer_sec = -1
	var dur_ms := float(rps.get("duration_ms", int(DEFAULT_RPS_DURATION_SEC * 1000.0)))
	_rps_duration_sec = maxf(1.0, dur_ms / 1000.0)
	_rps_remaining_sec = clampf(float(rps.get("remaining_ms", dur_ms)) / 1000.0, 0.0, _rps_duration_sec)
	_rps_timer_paused = bool(rps.get("timer_paused", not both_connected))
	_in_reveal = reveal is Dictionary
	_need_my_pick = (not _in_reveal) and (not is_spectator) and my_choice.is_empty() and both_connected

	_left_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff7e0"), CandyTheme.COLOR_INK, 22, 3, 16, 6))
	_right_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("f3ecff"), CandyTheme.COLOR_INK, 22, 3, 16, 6))

	if reveal is Dictionary:
		var choices: Dictionary = reveal.get("choices", {})
		var lc := str(choices.get(left_side, ""))
		var rc := str(choices.get(right_side, ""))
		var winner := str(reveal.get("winner", "tie"))
		var timed_out_raw: Variant = reveal.get("timed_out_sides", [])
		var timed_out_sides: Array = timed_out_raw if timed_out_raw is Array else []
		var left_timed_out := (left_side in timed_out_sides) or lc.is_empty()
		var right_timed_out := (right_side in timed_out_sides) or rc.is_empty()
		var any_timeout := left_timed_out or right_timed_out
		_reveal_timed_out = any_timeout

		if left_timed_out:
			_left_icon.texture = CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY)
			_left_status.text = "超时未出拳（判负）" if winner != "tie" else "超时未出拳"
			_left_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffecea"), CandyTheme.COLOR_CORAL, 22, 3, 16, 6))
		else:
			_left_icon.texture = CandyTheme.get_rps_tex(lc)
			_left_status.text = "出拳：%s" % str(CandyTheme.RPS_META.get(lc, {}).get("name", lc))
			if winner == left_side:
				_left_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6faee"), CandyTheme.COLOR_MINT, 22, 3, 16, 6))

		if right_timed_out:
			_right_icon.texture = CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY)
			_right_status.text = "超时未出拳（判负）" if winner != "tie" else "超时未出拳"
			_right_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffecea"), CandyTheme.COLOR_CORAL, 22, 3, 16, 6))
		else:
			_right_icon.texture = CandyTheme.get_rps_tex(rc)
			_right_status.text = "出拳：%s" % str(CandyTheme.RPS_META.get(rc, {}).get("name", rc))
			if winner == right_side:
				_right_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6faee"), CandyTheme.COLOR_MINT, 22, 3, 16, 6))

		var key := "%d:%s:%s:%s:%s" % [int(reveal.get("round", round_num)), lc, rc, winner, str(any_timeout)]
		if key != _last_reveal_key:
			_last_reveal_key = key
			AudioDirector.play_cue("timer.timeout" if any_timeout else "rps.reveal")

		if winner == "tie":
			if any_timeout:
				_result_label.text = "双方均 10 秒超时未出拳！本轮平局，准备开启第 %d 轮重赛…" % (round_num + 1)
			else:
				_result_label.text = "平局！准备开启第 %d 轮重赛…" % (round_num + 1)
			_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff5cc"), CandyTheme.COLOR_GOLD_DARK, 16, 3, 12, 3))
		elif any_timeout:
			var loser := "p2" if winner == "p1" else "p1"
			var loser_name := left_title if loser == left_side else right_title
			var win_name := left_title if winner == left_side else right_title
			if not is_spectator and winner == my_role:
				_result_label.text = "对手 10 秒超时未出拳，自动判负！你赢得先手，即将率先攻击…"
				_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6faee"), CandyTheme.COLOR_MINT, 16, 3, 12, 3))
			elif not is_spectator and loser == my_role:
				_result_label.text = "10 秒超时未出拳，本轮自动判负！%s 赢得先手，即将进入攻击阶段…" % win_name
				_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffecea"), CandyTheme.COLOR_CORAL, 16, 3, 12, 3))
			else:
				_result_label.text = "%s 10 秒超时未出拳自动判负！%s 赢得先手，即将进入攻击阶段…" % [loser_name, win_name]
				_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6f3ff"), CandyTheme.COLOR_SKY, 16, 3, 12, 3))
		elif not is_spectator and winner == my_role:
			_result_label.text = "你赢得先手！即将率先发起攻击…"
			_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6faee"), CandyTheme.COLOR_MINT, 16, 3, 12, 3))
		else:
			var win_name := left_title if winner == left_side else right_title
			_result_label.text = "%s 赢得先手！即将进入攻击阶段…" % win_name
			_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6f3ff"), CandyTheme.COLOR_SKY, 16, 3, 12, 3))

		for choice: String in _choice_buttons:
			(_choice_buttons[choice] as Button).disabled = true
	else:
		_last_reveal_key = ""
		_reveal_timed_out = false
		if not is_spectator and not my_choice.is_empty():
			_left_icon.texture = CandyTheme.get_rps_tex(my_choice)
			_left_status.text = "已锁拳：%s（等待对手）" % str(CandyTheme.RPS_META.get(my_choice, {}).get("name", my_choice))
		else:
			_left_icon.texture = CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY)
			_left_status.text = "已锁拳！" if bool(left_seat.get("rps_picked", false)) else "等待选择手势…"

		_right_icon.texture = CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY)
		_right_status.text = "对手已锁拳，等你落子！" if bool(right_seat.get("rps_picked", false)) else "对手正在思考出拳…"

		if is_spectator:
			_result_label.text = "观战中：等待两位玩家完成石头剪刀布…"
			_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_WARM_PANEL, CandyTheme.COLOR_WARM_BORDER, 16, 2, 10, 2))
		elif not my_choice.is_empty():
			_result_label.text = "你已出拳，等待对手确认后同步揭晓！"
			_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e6f3ff"), CandyTheme.COLOR_SKY, 16, 3, 12, 3))
		else:
			_result_label.text = "请在 10 秒内点击下方「石头 / 剪刀 / 布」出拳，超时未操作自动判负！"
			_result_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff8db"), CandyTheme.COLOR_INK, 16, 3, 12, 3))

		var can_pick := (not is_spectator) and my_choice.is_empty() and both_connected
		for choice: String in _choice_buttons:
			(_choice_buttons[choice] as Button).disabled = not can_pick
	_refresh_rps_timer(true)
	_choice_row.visible = not is_spectator


func _refresh_rps_timer(allow_alarm: bool) -> void:
	var sec := 0 if _in_reveal else int(ceil(_rps_remaining_sec))
	var mode := "reveal_timeout" if (_in_reveal and _reveal_timed_out) else ("reveal" if _in_reveal else ("paused" if _rps_timer_paused else ("urgent" if sec <= ALARM_THRESHOLD_SEC else ("warn" if sec <= 5 else "normal"))))
	var role_mode := "%s:%s" % [mode, "need" if _need_my_pick else "wait"]
	if sec != _last_rendered_timer_sec or role_mode != _last_rendered_timer_mode:
		_last_rendered_timer_sec = sec
		_last_rendered_timer_mode = role_mode
		var mins := sec / 60
		var rem_sec := sec % 60
		_timer_label.text = "%02d:%02d" % [mins, rem_sec]
		if mode == "reveal_timeout":
			_timer_caption.text = "超时判负"
			_timer_caption.add_theme_color_override("font_color", Color("b71c1c"))
			_timer_label.add_theme_color_override("font_color", Color("b71c1c"))
			_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("ffd6d4"), CandyTheme.COLOR_CORAL, 14, 5))
		elif mode == "reveal":
			_timer_caption.text = "本轮揭晓"
			_timer_label.text = "已定"
			_timer_caption.add_theme_color_override("font_color", Color("146c43"))
			_timer_label.add_theme_color_override("font_color", Color("146c43"))
			_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("e3f9ef"), CandyTheme.COLOR_MINT, 14, 5))
		elif mode == "paused":
			_timer_caption.text = "计时暂停"
			_timer_caption.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
			_timer_label.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
			_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("efe7df"), CandyTheme.COLOR_WARM_BORDER, 14, 5))
		elif mode == "urgent":
			_timer_caption.text = "快出拳!" if _need_my_pick else "对手倒计时"
			_timer_caption.add_theme_color_override("font_color", Color("b71c1c"))
			_timer_label.add_theme_color_override("font_color", Color("b71c1c"))
			_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("ffd6d4"), CandyTheme.COLOR_CORAL, 14, 5))
		elif mode == "warn":
			_timer_caption.text = "抓紧出拳" if _need_my_pick else "等待对手"
			_timer_caption.add_theme_color_override("font_color", Color("7a5300"))
			_timer_label.add_theme_color_override("font_color", Color("7a5300"))
			_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("ffe8b8"), CandyTheme.COLOR_GOLD_DARK, 14, 5))
		else:
			_timer_caption.text = "出拳计时" if _need_my_pick else "已锁拳 · 等待对手"
			_timer_caption.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
			_timer_label.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
			_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("fff0b8") if _need_my_pick else Color("eef5ff"), CandyTheme.COLOR_INK if _need_my_pick else CandyTheme.COLOR_SKY, 14, 5))

	if allow_alarm and _need_my_pick and (not _in_reveal) and (not _rps_timer_paused) and sec >= 1 and sec <= ALARM_THRESHOLD_SEC and sec < _last_alarm_second:
		_last_alarm_second = sec
		var pitch := 1.0 + float(ALARM_THRESHOLD_SEC - sec) * 0.08
		AudioDirector.play_cue("timer.alarm", pitch)
		_pulse_timer_pill()


func _pulse_timer_pill() -> void:
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	_timer_pill.pivot_offset = _timer_pill.size * 0.5
	var tween := create_tween()
	tween.tween_property(_timer_pill, "scale", Vector2(1.10, 1.10), 0.08)
	tween.tween_property(_timer_pill, "scale", Vector2.ONE, 0.14)
