class_name BattleStage
extends VBoxContainer

signal attack_submitted(color_id: String)

const CandySlotType := preload("res://scripts/game/candy_slot.gd")
const KICK_PREVIEW_DURATION := 1.15
const DEFAULT_TURN_DURATION_SEC := 60.0
const ALARM_THRESHOLD_SEC := 5

var _turn_banner: PanelContainer
var _turn_label: Label
var _turn_timer_pill: PanelContainer
var _turn_timer_caption: Label
var _turn_timer_label: Label
var _banner_spacer: Control
var _sub_label: Label
var _mid_box: BoxContainer
var _left_card: PanelContainer
var _my_title_label: Label
var _my_remaining_pill: PanelContainer
var _my_remaining_label: Label
var _damage_banner: PanelContainer
var _damage_title_label: Label
var _damage_beans_row: HBoxContainer
var _my_slots: Array[CandySlot] = []
var _mini_grid: GridContainer
var _mystery_box_panel: PanelContainer
var _mystery_box_vbox: VBoxContainer
var _mystery_title: Label
var _mystery_parade: HBoxContainer
var _mystery_holders: Array[Control] = []
var _mystery_beans: Array[TextureRect] = []
var _launch_flash_label: Label
var _log_row: HBoxContainer
var _my_hist_title: Label
var _tl_title: Label
var _timeline_flow: HFlowContainer
var _my_history_flow: HFlowContainer
var _color_buttons: Dictionary = {}
var _color_button_inners: Dictionary = {}
var _color_button_icons: Dictionary = {}
var _color_button_labels: Dictionary = {}
var _atk_outer: BoxContainer
var _atk_colors_row: HBoxContainer
var _confirm_btn: Button
var _attack_panel: PanelContainer
var _portrait := false

var _pending_color := ""
var _can_attack := false
var _last_match_number := -1
var _last_timeline_count := -1
var _last_incoming_turn := -1
var _bob_time := 0.0

var _is_spectator := false
var _live_queue: Array = []
var _kick_preview_timer := 0.0
var _showing_kick_preview := false

var _turn_remaining_sec := DEFAULT_TURN_DURATION_SEC
var _turn_duration_sec := DEFAULT_TURN_DURATION_SEC
var _turn_timer_paused := false
var _alarm_turn_key := ""
var _last_alarm_second := ALARM_THRESHOLD_SEC + 1
var _last_rendered_timer_sec := -1
var _last_rendered_timer_mode := ""


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_build_ui()


func _build_ui() -> void:
	# 顶部回合横幅 + 非对称盲攻规则说明
	_turn_banner = PanelContainer.new()
	_turn_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff8db"), CandyTheme.COLOR_INK, 18, 3, 10, 4))
	add_child(_turn_banner)

	var banner_row := HBoxContainer.new()
	banner_row.add_theme_constant_override("separation", 12)
	_turn_banner.add_child(banner_row)

	_turn_label = CandyTheme.make_label("第 1 回合 · 轮到你暗选颜色！", 22, CandyTheme.COLOR_INK, CandyTheme.FONT_TITLE_PATH)
	_turn_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	banner_row.add_child(_turn_label)

	# 60 秒回合思考倒计时胶囊（最后 5 秒变红脉冲并鸣响警报）
	_turn_timer_pill = PanelContainer.new()
	_turn_timer_pill.name = "TurnTimerPill"
	_turn_timer_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_turn_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("fff0b8"), CandyTheme.COLOR_INK, 12, 4))
	banner_row.add_child(_turn_timer_pill)
	var timer_h := HBoxContainer.new()
	timer_h.add_theme_constant_override("separation", 6)
	_turn_timer_pill.add_child(timer_h)
	_turn_timer_caption = CandyTheme.make_label("思考计时", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	timer_h.add_child(_turn_timer_caption)
	_turn_timer_label = CandyTheme.make_label("01:00", 20, CandyTheme.COLOR_INK, CandyTheme.FONT_SCORE_PATH)
	timer_h.add_child(_turn_timer_label)

	_banner_spacer = Control.new()
	_banner_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner_row.add_child(_banner_spacer)

	_sub_label = CandyTheme.make_label("盲攻规则：看不到己方攻效，受击立见少豆 · 每步限 60 秒", 12, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	banner_row.add_child(_sub_label)

	# 主体左右分栏：左侧=你的实时糖豆队列（挨打立见消失与补位）；右侧=对手密封盲盒舞台 + 时间线
	_mid_box = BoxContainer.new()
	_mid_box.vertical = false
	_mid_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mid_box.add_theme_constant_override("separation", 14)
	add_child(_mid_box)

	# 左栏：你的实时剩余糖豆队列与即时受击提示
	_left_card = PanelContainer.new()
	_left_card.custom_minimum_size.x = 432.0
	_left_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 18, 3, 12, 4))
	_mid_box.add_child(_left_card)

	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 6)
	_left_card.add_child(left_vbox)

	var left_head := HBoxContainer.new()
	left_head.add_theme_constant_override("separation", 8)
	left_vbox.add_child(left_head)

	_my_title_label = CandyTheme.make_label("我的当前糖豆队列", 15, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	left_head.add_child(_my_title_label)

	var left_sp := Control.new()
	left_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_head.add_child(left_sp)

	_my_remaining_pill = PanelContainer.new()
	_my_remaining_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("e3f9ef"), CandyTheme.COLOR_MINT, 10, 3))
	_my_remaining_label = CandyTheme.make_label("剩余 25 / 25", 13, Color("146c43"), CandyTheme.FONT_BOLD_PATH)
	_my_remaining_pill.add_child(_my_remaining_label)
	left_head.add_child(_my_remaining_pill)

	# 即时受击提示条（对手刚攻击完立即展示哪些豆子没了！）
	_damage_banner = PanelContainer.new()
	_damage_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_WARM_PANEL, CandyTheme.COLOR_WARM_BORDER, 12, 2, 7, 1))
	left_vbox.add_child(_damage_banner)

	var dmg_v := VBoxContainer.new()
	dmg_v.add_theme_constant_override("separation", 3)
	_damage_banner.add_child(dmg_v)

	_damage_title_label = CandyTheme.make_label("目前完好无损 · 对手攻击后将立刻显示你少了哪些糖豆", 12, CandyTheme.COLOR_MUTED, CandyTheme.FONT_MEDIUM_PATH)
	_damage_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dmg_v.add_child(_damage_title_label)

	_damage_beans_row = HBoxContainer.new()
	_damage_beans_row.add_theme_constant_override("separation", 4)
	_damage_beans_row.visible = false
	dmg_v.add_child(_damage_beans_row)

	_mini_grid = GridContainer.new()
	_mini_grid.columns = 5
	_mini_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mini_grid.add_theme_constant_override("h_separation", 5)
	_mini_grid.add_theme_constant_override("v_separation", 5)
	left_vbox.add_child(_mini_grid)

	for i: int in TangdouProtocol.QUEUE_LENGTH:
		var slot: CandySlot = CandySlotType.new(i, true)
		_my_slots.append(slot)
		_mini_grid.add_child(slot)

	# 右栏：对手神秘对决盒 + 历史记录
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 10)
	_mid_box.add_child(right_col)

	_mystery_box_panel = PanelContainer.new()
	_mystery_box_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mystery_box_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_LAVENDER_BG, CandyTheme.COLOR_LAVENDER, 20, 3, 14, 5))
	right_col.add_child(_mystery_box_panel)

	_mystery_box_vbox = VBoxContainer.new()
	_mystery_box_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_mystery_box_vbox.add_theme_constant_override("separation", 10)
	_mystery_box_panel.add_child(_mystery_box_vbox)

	_mystery_title = CandyTheme.make_label("对手的密封神秘糖豆盒（终局前严密保密）", 17, Color("4b2c85"), CandyTheme.FONT_BOLD_PATH)
	_mystery_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mystery_box_vbox.add_child(_mystery_title)

	# 7 颗神秘盲盒糖豆组成象征队列，表现悬念感（始终固定 7 颗，绝不反映对手真实剩余数量！）
	_mystery_parade = HBoxContainer.new()
	_mystery_parade.alignment = BoxContainer.ALIGNMENT_CENTER
	_mystery_parade.add_theme_constant_override("separation", 12)
	_mystery_box_vbox.add_child(_mystery_parade)
	for _i: int in 7:
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(72.0, 80.0)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pic := CandyTheme.make_texture_rect(CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY), Vector2(68.0, 68.0))
		pic.size = Vector2(68.0, 68.0)
		pic.position = Vector2(2.0, 6.0)
		holder.add_child(pic)
		_mystery_holders.append(holder)
		_mystery_beans.append(pic)
		_mystery_parade.add_child(holder)

	_launch_flash_label = CandyTheme.make_label("你暗选的颜色会秘密踢走对手队底糖豆（效果终局揭晓）；而对手攻你时，左侧会立刻显示你少了哪些豆！", 14, Color("5a3b96"), CandyTheme.FONT_MEDIUM_PATH)
	_launch_flash_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_launch_flash_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mystery_box_vbox.add_child(_launch_flash_label)

	# 两个小记录卡：我已选过的颜色（仅颜色，无效果） + 回合时间线（仅展示允许可见的信息）
	_log_row = HBoxContainer.new()
	_log_row.add_theme_constant_override("separation", 10)
	_log_row.custom_minimum_size.y = 114.0
	right_col.add_child(_log_row)

	var my_hist_card := PanelContainer.new()
	my_hist_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	my_hist_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_WARM_BORDER, 16, 2, 10, 2))
	_log_row.add_child(my_hist_card)
	var my_hist_v := VBoxContainer.new()
	my_hist_v.add_theme_constant_override("separation", 6)
	my_hist_card.add_child(my_hist_v)
	_my_hist_title = CandyTheme.make_label("我已暗选过的颜色（攻击效果保密）", 13, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	my_hist_v.add_child(_my_hist_title)
	var my_scroll := ScrollContainer.new()
	my_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	my_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	my_hist_v.add_child(my_scroll)
	_my_history_flow = HFlowContainer.new()
	_my_history_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_my_history_flow.add_theme_constant_override("h_separation", 6)
	_my_history_flow.add_theme_constant_override("v_separation", 6)
	my_scroll.add_child(_my_history_flow)

	var tl_card := PanelContainer.new()
	tl_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_WARM_BORDER, 16, 2, 10, 2))
	_log_row.add_child(tl_card)
	var tl_v := VBoxContainer.new()
	tl_v.add_theme_constant_override("separation", 6)
	tl_card.add_child(tl_v)
	_tl_title = CandyTheme.make_label("对局回合记录（我方出招保密 / 己方受击实时可见）", 13, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	tl_v.add_child(_tl_title)
	var tl_scroll := ScrollContainer.new()
	tl_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tl_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tl_v.add_child(tl_scroll)
	_timeline_flow = HFlowContainer.new()
	_timeline_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timeline_flow.add_theme_constant_override("h_separation", 6)
	_timeline_flow.add_theme_constant_override("v_separation", 6)
	tl_scroll.add_child(_timeline_flow)

	# 底部五色暗选攻击面板
	_attack_panel = PanelContainer.new()
	_attack_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 20, 3, 12, 5))
	add_child(_attack_panel)

	_atk_outer = BoxContainer.new()
	_atk_outer.vertical = false
	_atk_outer.alignment = BoxContainer.ALIGNMENT_CENTER
	_atk_outer.add_theme_constant_override("separation", 12)
	_attack_panel.add_child(_atk_outer)

	_atk_colors_row = HBoxContainer.new()
	_atk_colors_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_atk_colors_row.add_theme_constant_override("separation", 12)
	_atk_outer.add_child(_atk_colors_row)

	for c: String in TangdouProtocol.COLORS:
		var meta: Dictionary = CandyTheme.BEAN_META[c]
		var btn := Button.new()
		btn.name = "AttackColor_" + c
		btn.custom_minimum_size = Vector2(146.0, 74.0)
		CandyTheme.style_button(btn, meta.bg as Color, meta.text as Color, 16, 16, 10, 6)
		var inner := BoxContainer.new()
		inner.vertical = false
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		inner.add_theme_constant_override("separation", 8)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(inner)
		var icon := CandyTheme.make_texture_rect(CandyTheme.get_bean_tex(c), Vector2(46.0, 46.0))
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		inner.add_child(icon)
		var lbl := CandyTheme.make_label(str(meta.name), 18, meta.text as Color, CandyTheme.FONT_BOLD_PATH)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inner.add_child(lbl)
		btn.pressed.connect(func() -> void: _on_color_button_pressed(c))
		_color_buttons[c] = btn
		_color_button_inners[c] = inner
		_color_button_icons[c] = icon
		_color_button_labels[c] = lbl
		_atk_colors_row.add_child(btn)

	_confirm_btn = Button.new()
	_confirm_btn.name = "ConfirmAttackButton"
	_confirm_btn.text = "请选择一种颜色"
	_confirm_btn.custom_minimum_size = Vector2(215.0, 74.0)
	CandyTheme.style_button(_confirm_btn, CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 16, 16, 14, 10)
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	_atk_outer.add_child(_confirm_btn)


func set_portrait_layout(portrait: bool) -> void:
	_portrait = portrait
	add_theme_constant_override("separation", 6 if portrait else 10)
	_turn_label.add_theme_font_size_override("font_size", 16 if portrait else 22)
	_turn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if portrait else TextServer.AUTOWRAP_OFF
	_turn_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_banner_spacer.visible = not portrait
	_sub_label.visible = not portrait
	_turn_timer_caption.add_theme_font_size_override("font_size", 11 if portrait else 13)
	_turn_timer_label.add_theme_font_size_override("font_size", 18 if portrait else 20)

	_mid_box.vertical = portrait
	_mid_box.add_theme_constant_override("separation", 6 if portrait else 14)
	_left_card.custom_minimum_size.x = 0.0 if portrait else 432.0
	_left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_left_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mini_grid.add_theme_constant_override("h_separation", 4 if portrait else 5)
	_mini_grid.add_theme_constant_override("v_separation", 4 if portrait else 5)
	for slot: CandySlot in _my_slots:
		slot.set_mobile_compact(portrait)

	_mystery_box_panel.size_flags_vertical = Control.SIZE_FILL if portrait else Control.SIZE_EXPAND_FILL
	_mystery_box_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_LAVENDER_BG, CandyTheme.COLOR_LAVENDER, 16 if portrait else 20, 3, 8 if portrait else 14, 3 if portrait else 5))
	_mystery_box_vbox.add_theme_constant_override("separation", 4 if portrait else 10)
	_mystery_title.text = "对手密封盒（终局揭晓）" if portrait else "对手的密封神秘糖豆盒（终局前严密保密）"
	_mystery_title.add_theme_font_size_override("font_size", 13 if portrait else 17)
	_mystery_parade.add_theme_constant_override("separation", 6 if portrait else 12)
	var h_sz := Vector2(44.0, 42.0) if portrait else Vector2(72.0, 80.0)
	var b_sz := Vector2(38.0, 38.0) if portrait else Vector2(68.0, 68.0)
	for i: int in _mystery_holders.size():
		_mystery_holders[i].custom_minimum_size = h_sz
		_mystery_beans[i].custom_minimum_size = b_sz
		_mystery_beans[i].size = b_sz
		_mystery_beans[i].position = Vector2(3.0, 2.0) if portrait else Vector2(2.0, 6.0)
	_launch_flash_label.add_theme_font_size_override("font_size", 12 if portrait else 14)
	if _launch_flash_label.text.contains("左侧") and portrait:
		_launch_flash_label.text = _launch_flash_label.text.replace("左侧", "上方")
	elif _launch_flash_label.text.contains("上方") and not portrait:
		_launch_flash_label.text = _launch_flash_label.text.replace("上方", "左侧")

	_log_row.custom_minimum_size.y = 86.0 if portrait else 114.0
	_log_row.size_flags_vertical = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_log_row.add_theme_constant_override("separation", 6 if portrait else 10)
	_my_hist_title.text = "我已暗选（保密）" if portrait else "我已暗选过的颜色（攻击效果保密）"
	_my_hist_title.add_theme_font_size_override("font_size", 12 if portrait else 13)
	_tl_title.text = "回合记录" if portrait else "对局回合记录（我方出招保密 / 己方受击实时可见）"
	_tl_title.add_theme_font_size_override("font_size", 12 if portrait else 13)

	_attack_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 16 if portrait else 20, 3, 8 if portrait else 12, 4 if portrait else 5))
	_atk_outer.vertical = portrait
	_atk_outer.add_theme_constant_override("separation", 8 if portrait else 12)
	_atk_colors_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_atk_colors_row.add_theme_constant_override("separation", 6 if portrait else 12)
	for c: String in TangdouProtocol.COLORS:
		var btn: Button = _color_buttons[c]
		var inner: BoxContainer = _color_button_inners[c]
		var icon: TextureRect = _color_button_icons[c]
		var lbl: Label = _color_button_labels[c]
		btn.custom_minimum_size = Vector2(82.0, 64.0) if portrait else Vector2(146.0, 74.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
		inner.vertical = portrait
		inner.add_theme_constant_override("separation", 2 if portrait else 8)
		icon.custom_minimum_size = Vector2(34.0, 34.0) if portrait else Vector2(46.0, 46.0)
		lbl.add_theme_font_size_override("font_size", 13 if portrait else 18)
	_confirm_btn.custom_minimum_size = Vector2(0.0, 46.0) if portrait else Vector2(215.0, 74.0)
	_confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_last_rendered_timer_mode = ""
	_refresh_turn_timer(false)


func _process(delta: float) -> void:
	if not visible:
		return
	if not _turn_timer_paused and _turn_remaining_sec > 0.0:
		_turn_remaining_sec = maxf(0.0, _turn_remaining_sec - delta)
		_refresh_turn_timer(true)
	if _showing_kick_preview:
		_kick_preview_timer -= delta
		if _kick_preview_timer <= 0.0:
			_showing_kick_preview = false
			_render_live_queue(_live_queue, _is_spectator, true)
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	_bob_time += delta * 3.4
	for i: int in _mystery_beans.size():
		_mystery_beans[i].position.y = 6.0 + sin(_bob_time + float(i) * 0.7) * 5.0


func apply_state(snapshot: Dictionary, my_role: String) -> void:
	var match_num := int(snapshot.get("match_number", 1))
	if match_num != _last_match_number:
		_last_match_number = match_num
		_last_timeline_count = -1
		_last_incoming_turn = -1
		_showing_kick_preview = false
		_kick_preview_timer = 0.0
		_alarm_turn_key = ""
		_last_alarm_second = ALARM_THRESHOLD_SEC + 1
		_last_rendered_timer_sec = -1
		_last_rendered_timer_mode = ""

	var battle: Dictionary = snapshot.get("battle", {})
	var players: Dictionary = snapshot.get("players", {})
	var is_spectator := (my_role == "spectator")
	_is_spectator = is_spectator
	var current_turn := str(battle.get("current_turn", "p1"))
	var turn_num := int(battle.get("turn_number", 1))
	var both_connected := bool(snapshot.get("both_connected", false))

	var cur_name := CandyTheme.clean_name(str(players.get(current_turn, {}).get("name", "玩家")), "玩家")
	_can_attack = (not is_spectator) and (current_turn == my_role) and both_connected

	# 同步服务器权威的 60 秒回合思考倒计时；新回合自动重置最后 5 秒警报记录
	var turn_key := "%d:%d:%s" % [match_num, turn_num, current_turn]
	if turn_key != _alarm_turn_key:
		_alarm_turn_key = turn_key
		_last_alarm_second = ALARM_THRESHOLD_SEC + 1
		_last_rendered_timer_sec = -1
	var dur_ms := float(battle.get("turn_duration_ms", int(DEFAULT_TURN_DURATION_SEC * 1000.0)))
	_turn_duration_sec = maxf(1.0, dur_ms / 1000.0)
	_turn_remaining_sec = clampf(float(battle.get("turn_remaining_ms", dur_ms)) / 1000.0, 0.0, _turn_duration_sec)
	_turn_timer_paused = bool(battle.get("turn_timer_paused", not both_connected))

	if not both_connected:
		_turn_label.text = "第 %d 回合 · 对手暂时掉线，等待重连中…" % turn_num
		_turn_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffe9e9"), CandyTheme.COLOR_CORAL, 18, 3, 10, 4))
	elif _can_attack:
		_turn_label.text = "第 %d 回合 · 轮到你暗选颜色出招！" % turn_num
		_turn_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff6cc"), CandyTheme.COLOR_INK, 18, 3, 10, 4))
	else:
		_turn_label.text = "第 %d 回合 · 正在等待 %s 暗选颜色…" % [turn_num, cur_name]
		_turn_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e8f3ff"), CandyTheme.COLOR_SKY, 18, 3, 10, 4))

	_refresh_turn_timer(true)

	if not _can_attack:
		_pending_color = ""

	# 左侧：读取己方当前真实存活队列（若旧快照仅含 your_initial_queue 则优雅回退）
	var live_q: Array = battle.get("your_queue", battle.get("your_initial_queue", []))
	_live_queue = live_q.duplicate()
	var incoming_list: Array = battle.get("your_incoming", [])
	var incoming_by_turn: Dictionary = {}
	for inc: Variant in incoming_list:
		if inc is Dictionary:
			incoming_by_turn[int(inc.get("turn", 0))] = inc

	var latest_incoming: Dictionary = {}
	var latest_inc_turn := 0
	if not incoming_list.is_empty() and incoming_list[incoming_list.size() - 1] is Dictionary:
		latest_incoming = incoming_list[incoming_list.size() - 1]
		latest_inc_turn = int(latest_incoming.get("turn", 0))

	# 判断是否刚刚收到一条新的受击事件（非首次载入/重连）
	var triggered_new_hit := (not is_spectator) and (_last_incoming_turn >= 0) and (latest_inc_turn > _last_incoming_turn)
	_last_incoming_turn = latest_inc_turn

	# 更新左侧头部剩余徽章与受击横幅
	_update_remaining_badge(is_spectator, _live_queue.size())
	_update_damage_banner(is_spectator, latest_incoming)

	# 左侧 5×5 棋盘渲染：刚挨打命中时先闪烁展示被踢飞的豆子 1.15 秒，再自动切到向前补位后的队列
	if triggered_new_hit and bool(latest_incoming.get("hit", false)) and not bool(TuningStore.get_value("ui.reduced_motion", false)):
		var before_q: Array = latest_incoming.get("before_queue", [])
		var hit_idx := int(latest_incoming.get("hit_index", -1))
		if not before_q.is_empty() and hit_idx >= 0:
			_showing_kick_preview = true
			_kick_preview_timer = KICK_PREVIEW_DURATION
			_render_kick_preview(before_q, hit_idx)
			_play_damage_shake()
		else:
			_showing_kick_preview = false
			_render_live_queue(_live_queue, is_spectator, true)
	elif not _showing_kick_preview:
		_render_live_queue(_live_queue, is_spectator, false)

	# 刷新我已选过的颜色（绝不含己方攻击命中/踢豆信息！）
	for child: Node in _my_history_flow.get_children():
		child.queue_free()
	var my_attacks: Array = battle.get("your_attacks", [])
	if my_attacks.is_empty():
		_my_history_flow.add_child(CandyTheme.make_label("尚未出招", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_REGULAR_PATH))
	else:
		for item: Variant in my_attacks:
			if not item is Dictionary:
				continue
			var t_idx := int(item.get("turn", 0))
			var is_timeout := bool(item.get("timed_out", false)) or str(item.get("color", "")).is_empty()
			var pill := PanelContainer.new()
			if is_timeout:
				pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("efe7df"), CandyTheme.COLOR_WARM_BORDER, 8, 3))
				pill.add_child(CandyTheme.make_label("#%d 超时放弃" % t_idx, 12, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH))
				_my_history_flow.add_child(pill)
				continue
			var c := str(item.get("color", "red"))
			var meta: Dictionary = CandyTheme.BEAN_META.get(c, CandyTheme.BEAN_META["red"])
			pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(meta.bg as Color, meta.color as Color, 8, 3))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 4)
			row.add_child(CandyTheme.make_texture_rect(CandyTheme.get_bean_tex(c), Vector2(16.0, 16.0)))
			row.add_child(CandyTheme.make_label("#%d %s" % [t_idx, str(meta.short)], 12, meta.text as Color, CandyTheme.FONT_BOLD_PATH))
			pill.add_child(row)
			_my_history_flow.add_child(pill)

	# 刷新回合时间线（我方出招严格保密；对手打我的那回合显示我掉了几颗）
	var timeline: Array = battle.get("turn_timeline", [])
	for child: Node in _timeline_flow.get_children():
		child.queue_free()
	if timeline.is_empty():
		_timeline_flow.add_child(CandyTheme.make_label("开局第一招蓄势待发…", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_REGULAR_PATH))
	else:
		var start_i := maxi(0, timeline.size() - 18)
		for idx: int in range(start_i, timeline.size()):
			var entry: Dictionary = timeline[idx]
			var t_no := int(entry.get("turn", idx + 1))
			var who := str(entry.get("attacker", "p1"))
			var is_timeout := bool(entry.get("timed_out", false))
			var is_mine := (not is_spectator and who == my_role)
			var who_name := "你" if is_mine else CandyTheme.clean_name(str(players.get(who, {}).get("name", who)), who)
			var pill := PanelContainer.new()
			var pill_text := "R%d %s 已出招" % [t_no, who_name]
			var pill_bg := Color("fff3e0") if is_mine else Color("f3ecff")
			var pill_border := CandyTheme.COLOR_WARM_BORDER
			if is_timeout:
				pill_text = "R%d %s 超时放弃" % [t_no, who_name]
				pill_bg = Color("efe7df")
				pill_border = CandyTheme.COLOR_GOLD_DARK
			elif (not is_mine) and (not is_spectator) and incoming_by_turn.has(t_no):
				var inc_item: Dictionary = incoming_by_turn[t_no]
				var rem_n := int(inc_item.get("removed_count", 0))
				if rem_n > 0:
					pill_text = "R%d %s 踢掉你 %d 颗" % [t_no, who_name, rem_n]
					pill_bg = Color("ffe6e4")
					pill_border = CandyTheme.COLOR_CORAL
				else:
					pill_text = "R%d %s 未命中" % [t_no, who_name]
					pill_bg = Color("e3f9ef")
					pill_border = CandyTheme.COLOR_MINT
			pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(pill_bg, pill_border, 8, 3))
			pill.add_child(CandyTheme.make_label(pill_text, 12, CandyTheme.COLOR_INK, CandyTheme.FONT_MEDIUM_PATH))
			_timeline_flow.add_child(pill)

	# 新回合反馈：自己出招 -> 保持盲盒悬念；对手出招打自己 -> 立刻播报受击音效与结果！
	if _last_timeline_count >= 0 and timeline.size() > _last_timeline_count:
		var latest: Dictionary = timeline[timeline.size() - 1]
		var t_no := int(latest.get("turn", timeline.size()))
		var actor := str(latest.get("attacker", "p1"))
		var is_timeout := bool(latest.get("timed_out", false))
		var actor_name := "你" if (not is_spectator and actor == my_role) else CandyTheme.clean_name(str(players.get(actor, {}).get("name", "对手")), "对手")
		if is_timeout:
			if (not is_spectator) and actor == my_role:
				_launch_flash_label.text = "第 %d 回合超时！60 秒内未完成操作，已视为放弃本回合，轮到对手出招！" % t_no
			elif not is_spectator:
				_launch_flash_label.text = "第 %d 回合：%s 思考超时已放弃本回合操作，你的糖豆一颗没少，现在轮到你出招！" % [t_no, actor_name]
			else:
				_launch_flash_label.text = "第 %d 回合：%s 思考超过 60 秒，已自动放弃本回合操作！" % [t_no, actor_name]
			AudioDirector.play_cue("timer.timeout")
		elif (not is_spectator) and actor != my_role and incoming_by_turn.has(t_no):
			var inc_now: Dictionary = incoming_by_turn[t_no]
			var removed_n := int(inc_now.get("removed_count", 0))
			if removed_n > 0:
				_launch_flash_label.text = "第 %d 回合：%s 发起攻击！你的队底 %d 颗糖豆已被踢走，快看%s最新队列！" % [t_no, actor_name, removed_n, "上方" if _portrait else "左侧"]
				AudioDirector.play_cue("replay.kick")
			else:
				_launch_flash_label.text = "第 %d 回合：%s 发起攻击，但你的糖豆一颗没掉（对手空招）！" % [t_no, actor_name]
				AudioDirector.play_cue("bean.pop", 1.15)
		else:
			_launch_flash_label.text = "第 %d 回合：%s 已向对手盲盒发出暗选！具体战果在胜负揭晓前严格保密！" % [t_no, actor_name]
			_play_mystery_pulse()
			AudioDirector.play_cue("battle.launch")
	elif timeline.is_empty():
		_launch_flash_label.text = "你暗选的颜色会秘密踢走对手队底糖豆（效果终局揭晓）；而对手攻你时，%s会立刻显示你少了哪些豆！" % ("上方" if _portrait else "左侧")
	_last_timeline_count = timeline.size()

	_attack_panel.visible = not is_spectator
	_refresh_color_buttons()


func _update_remaining_badge(is_spectator: bool, remaining: int) -> void:
	if is_spectator:
		_my_title_label.text = "双方糖豆队列（观战保密）"
		_my_remaining_label.text = "终局揭晓"
		_my_remaining_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(CandyTheme.COLOR_LAVENDER_BG, CandyTheme.COLOR_LAVENDER, 10, 3))
		_my_remaining_label.add_theme_color_override("font_color", Color("4b2c85"))
		return
	_my_title_label.text = "我的当前糖豆队列"
	_my_remaining_label.text = "剩余 %d / %d" % [remaining, TangdouProtocol.QUEUE_LENGTH]
	if remaining <= 6:
		_my_remaining_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("ffe2e0"), CandyTheme.COLOR_CORAL, 10, 3))
		_my_remaining_label.add_theme_color_override("font_color", Color("b71c1c"))
	elif remaining <= 14:
		_my_remaining_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("fff4cc"), CandyTheme.COLOR_GOLD_DARK, 10, 3))
		_my_remaining_label.add_theme_color_override("font_color", Color("7a5300"))
	else:
		_my_remaining_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("e3f9ef"), CandyTheme.COLOR_MINT, 10, 3))
		_my_remaining_label.add_theme_color_override("font_color", Color("146c43"))


func _update_damage_banner(is_spectator: bool, latest_incoming: Dictionary) -> void:
	for child: Node in _damage_beans_row.get_children():
		child.queue_free()
	if is_spectator:
		_damage_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_LAVENDER_BG, CandyTheme.COLOR_LAVENDER, 12, 2, 7, 1))
		_damage_title_label.text = "观战视角在分出胜负前隐藏双方真实队列，终局自动全场揭晓。"
		_damage_title_label.add_theme_color_override("font_color", Color("4b2c85"))
		_damage_beans_row.visible = false
		return
	if latest_incoming.is_empty():
		_damage_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_WARM_PANEL, CandyTheme.COLOR_WARM_BORDER, 12, 2, 7, 1))
		_damage_title_label.text = "目前完好无损 · 对手攻击后这里会立刻显示你少了哪些糖豆"
		_damage_title_label.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
		_damage_beans_row.visible = false
		return

	var t_no := int(latest_incoming.get("turn", 0))
	var is_timeout := bool(latest_incoming.get("timed_out", false))
	var hit := bool(latest_incoming.get("hit", false))
	var removed_beans: Array = latest_incoming.get("removed_beans", [])
	var removed_n := int(latest_incoming.get("removed_count", removed_beans.size()))
	if is_timeout:
		_damage_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e8fbf2"), CandyTheme.COLOR_MINT, 12, 2, 7, 1))
		_damage_title_label.text = "第 %d 回合安全！对手思考超时放弃本回合，你的糖豆完好无损！" % t_no
		_damage_title_label.add_theme_color_override("font_color", Color("146c43"))
		_damage_beans_row.visible = false
		return
	if not hit or removed_n <= 0:
		_damage_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("e8fbf2"), CandyTheme.COLOR_MINT, 12, 2, 7, 1))
		_damage_title_label.text = "第 %d 回合安全！对手这一招未命中，你的糖豆一颗没少！" % t_no
		_damage_title_label.add_theme_color_override("font_color", Color("146c43"))
		_damage_beans_row.visible = false
		return

	_damage_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffecea"), CandyTheme.COLOR_CORAL, 12, 2, 7, 1))
	_damage_title_label.text = "第 %d 回合挨打！队底 #1~#%d 共 %d 颗被踢走（后方已补位）：" % [t_no, removed_n, removed_n]
	_damage_title_label.add_theme_color_override("font_color", Color("b71c1c"))
	_damage_beans_row.visible = true

	var max_icons := mini(removed_beans.size(), 8)
	for i: int in max_icons:
		var cid := str(removed_beans[i])
		var chip := PanelContainer.new()
		var meta: Dictionary = CandyTheme.BEAN_META.get(cid, CandyTheme.BEAN_META["red"])
		chip.add_theme_stylebox_override("panel", CandyTheme.make_pill(meta.bg as Color, meta.color as Color, 4, 1))
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 2)
		r.add_child(CandyTheme.make_texture_rect(CandyTheme.get_bean_tex(cid), Vector2(15.0, 15.0)))
		r.add_child(CandyTheme.make_label(str(meta.short), 10, meta.text as Color, CandyTheme.FONT_BOLD_PATH))
		chip.add_child(r)
		_damage_beans_row.add_child(chip)
	if removed_beans.size() > max_icons:
		_damage_beans_row.add_child(CandyTheme.make_label("等 %d 颗" % removed_beans.size(), 11, Color("b71c1c"), CandyTheme.FONT_BOLD_PATH))


func _render_kick_preview(before_queue: Array, hit_index: int) -> void:
	for i: int in _my_slots.size():
		if i < before_queue.size():
			var tag := "命中" if i == hit_index else ("踢走" if i < hit_index else ("尾" if i == before_queue.size() - 1 else ""))
			_my_slots[i].configure(i, str(before_queue[i]), false, tag)
			if i == hit_index:
				_my_slots[i].set_highlight_mode("target")
				_my_slots[i].play_pop_anim()
			elif i < hit_index:
				_my_slots[i].set_highlight_mode("kicked")
			else:
				_my_slots[i].set_highlight_mode("normal")
		else:
			_my_slots[i].configure(i, "", false, "空")
			_my_slots[i].set_highlight_mode("empty")


func _render_live_queue(queue: Array, is_spectator: bool, pop_bottom: bool) -> void:
	for i: int in _my_slots.size():
		if is_spectator:
			var s_tag := "底" if i == 0 else ("尾" if i == TangdouProtocol.QUEUE_LENGTH - 1 else "")
			_my_slots[i].configure(i, "mystery", false, s_tag)
		elif i < queue.size():
			var tag := "底" if i == 0 else ("尾" if i == queue.size() - 1 else "")
			_my_slots[i].configure(i, str(queue[i]), false, tag)
			_my_slots[i].set_highlight_mode("normal")
			if pop_bottom and i == 0:
				_my_slots[i].play_pop_anim()
		else:
			_my_slots[i].configure(i, "", false, "空")
			_my_slots[i].set_highlight_mode("empty")


func _refresh_color_buttons() -> void:
	for c: String in TangdouProtocol.COLORS:
		var btn: Button = _color_buttons[c]
		var meta: Dictionary = CandyTheme.BEAN_META[c]
		btn.disabled = not _can_attack
		if _pending_color == c and _can_attack:
			CandyTheme.style_button(btn, (meta.color as Color).lightened(0.28), CandyTheme.COLOR_INK, 16, 16, 10, 6)
		else:
			CandyTheme.style_button(btn, meta.bg as Color, meta.text as Color, 16, 16, 10, 6)

	if not _can_attack:
		_confirm_btn.disabled = true
		_confirm_btn.text = "等待对手出招…"
		CandyTheme.style_button(_confirm_btn, Color("ebe3d9"), CandyTheme.COLOR_MUTED, 15, 16, 14, 10)
	elif _pending_color.is_empty():
		_confirm_btn.disabled = true
		_confirm_btn.text = "先点击选色"
		CandyTheme.style_button(_confirm_btn, Color("ffe8a3"), CandyTheme.COLOR_MUTED, 15, 16, 14, 10)
	else:
		_confirm_btn.disabled = false
		var cname := str(CandyTheme.BEAN_META[_pending_color].name)
		_confirm_btn.text = "确认盲攻「%s」！" % cname
		CandyTheme.style_button(_confirm_btn, CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 17, 16, 14, 10)


func _on_color_button_pressed(color_id: String) -> void:
	if not _can_attack:
		return
	AudioDirector.unlock_audio()
	if _pending_color == color_id:
		_submit_attack(color_id)
	else:
		_pending_color = color_id
		AudioDirector.play_cue("bean.pop", 1.08)
		_refresh_color_buttons()


func _on_confirm_pressed() -> void:
	if not _can_attack or _pending_color.is_empty():
		return
	AudioDirector.unlock_audio()
	_submit_attack(_pending_color)


func _submit_attack(color_id: String) -> void:
	_pending_color = ""
	_can_attack = false
	_refresh_color_buttons()
	attack_submitted.emit(color_id)


func _play_mystery_pulse() -> void:
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	_mystery_box_panel.pivot_offset = _mystery_box_panel.size * 0.5
	var tween := create_tween()
	tween.tween_property(_mystery_box_panel, "scale", Vector2(1.03, 0.97), 0.09)
	tween.tween_property(_mystery_box_panel, "scale", Vector2(0.98, 1.02), 0.09)
	tween.tween_property(_mystery_box_panel, "scale", Vector2.ONE, 0.10)


func _play_damage_shake() -> void:
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	_left_card.pivot_offset = _left_card.size * 0.5
	var tween := create_tween()
	tween.tween_property(_left_card, "scale", Vector2(1.025, 0.975), 0.08)
	tween.tween_property(_left_card, "scale", Vector2(0.985, 1.015), 0.08)
	tween.tween_property(_left_card, "scale", Vector2.ONE, 0.09)


func _refresh_turn_timer(allow_alarm: bool) -> void:
	var sec := int(ceil(_turn_remaining_sec))
	var mode := "paused" if _turn_timer_paused else ("urgent" if (sec <= ALARM_THRESHOLD_SEC and sec > 0) else ("warn" if sec <= 15 else "normal"))
	var role_mode := "%s:%s" % [mode, "mine" if _can_attack else "other"]
	if sec != _last_rendered_timer_sec or role_mode != _last_rendered_timer_mode:
		_last_rendered_timer_sec = sec
		_last_rendered_timer_mode = role_mode
		var mins := sec / 60
		var rem_sec := sec % 60
		_turn_timer_label.text = "%02d:%02d" % [mins, rem_sec]
		if _turn_timer_paused:
			_turn_timer_caption.text = "计时暂停"
			_turn_timer_caption.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
			_turn_timer_label.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
			_turn_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("efe7df"), CandyTheme.COLOR_WARM_BORDER, 12, 4))
		elif mode == "urgent":
			_turn_timer_caption.text = "快出招!" if _can_attack else "对手倒计时"
			_turn_timer_caption.add_theme_color_override("font_color", Color("b71c1c"))
			_turn_timer_label.add_theme_color_override("font_color", Color("b71c1c"))
			_turn_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("ffd6d4"), CandyTheme.COLOR_CORAL, 12, 4))
			if _can_attack:
				_turn_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffecea"), CandyTheme.COLOR_CORAL, 18, 3, 10, 4))
		elif mode == "warn":
			_turn_timer_caption.text = "剩余时间" if _can_attack else "对手计时"
			_turn_timer_caption.add_theme_color_override("font_color", Color("7a5300"))
			_turn_timer_label.add_theme_color_override("font_color", Color("7a5300"))
			_turn_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("ffe8b8"), CandyTheme.COLOR_GOLD_DARK, 12, 4))
		else:
			_turn_timer_caption.text = "思考计时" if _can_attack else "对手计时"
			_turn_timer_caption.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
			_turn_timer_label.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
			_turn_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("fff0b8") if _can_attack else Color("eef5ff"), CandyTheme.COLOR_INK if _can_attack else CandyTheme.COLOR_SKY, 12, 4))

	# 轮到己方出招时，倒数最后 5 秒（5, 4, 3, 2, 1）每秒发出递增音调的警报声与脉冲动画
	if allow_alarm and _can_attack and (not _turn_timer_paused) and sec >= 1 and sec <= ALARM_THRESHOLD_SEC and sec < _last_alarm_second:
		_last_alarm_second = sec
		var pitch := 0.94 + float(ALARM_THRESHOLD_SEC - sec) * 0.075
		AudioDirector.play_cue("timer.alarm", pitch)
		_play_timer_urgent_pulse()


func _play_timer_urgent_pulse() -> void:
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	_turn_timer_pill.pivot_offset = _turn_timer_pill.size * 0.5
	var tween := create_tween()
	tween.tween_property(_turn_timer_pill, "scale", Vector2(1.10, 1.10), 0.09)
	tween.tween_property(_turn_timer_pill, "scale", Vector2.ONE, 0.14)
