class_name PrepStage
extends VBoxContainer

signal arrangement_updated(queue: Array)
signal arrangement_lock_toggled(locked: bool, queue: Array)

const CandySlotType := preload("res://scripts/game/candy_slot.gd")

const DRAG_THRESHOLD_DESKTOP_PX := 6.0
const DRAG_THRESHOLD_MOBILE_PX := 8.0
const SHIFT_STAGGER_SEC := 0.014
const SHIFT_STAGGER_MAX_SEC := 0.06
const SHIFT_SFX_COOLDOWN_MS := 45

var _queue: Array[String] = []
var _locked := false
var _selected_idx := -1
var _is_spectator := false
var _initialized_match := -1

var _timer_label: Label
var _timer_caption: Label
var _timer_pill: PanelContainer
var _top_bar: BoxContainer
var _top_pair_row: HBoxContainer
var _count_panel: PanelContainer
var _count_row: HBoxContainer
var _opp_panel: PanelContainer
var _guide_row: BoxContainer
var _guide_title: Label
var _grid: GridContainer
var _footer_box: BoxContainer
var _tools_flow: HFlowContainer
var _footer_spacer: Control
var _opponent_status: Label
var _count_labels: Dictionary = {}
var _slots: Array[CandySlot] = []
var _lock_btn: Button
var _preset_buttons: Array[Button] = []
var _move_prev_btn: Button
var _move_next_btn: Button
var _status_hint: Label
var _portrait := false

# 实时拖拽插入重排状态
var _press_idx := -1
var _press_global_pos := Vector2.ZERO
var _is_dragging := false
var _drag_started_by_pointer := false
var _drag_origin_idx := -1
var _drag_current_idx := -1
var _drag_color_id := ""
var _drag_start_queue: Array[String] = []
var _drag_pointer_pos := Vector2.ZERO
var _drag_prev_pointer_x := 0.0
var _drag_grab_offset := Vector2.ZERO
var _drag_tilt_rad := 0.0
var _drag_shift_count := 0
var _last_shift_sfx_ms := 0

var _drag_ghost: PanelContainer
var _drag_ghost_vbox: VBoxContainer
var _drag_ghost_idx_label: Label
var _drag_ghost_icon: TextureRect
var _drag_ghost_scale_tween: Tween


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_build_ui()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if not is_visible_in_tree():
			if _is_dragging:
				_cancel_drag(true, false)
			elif _press_idx >= 0 and _press_idx < _slots.size():
				_slots[_press_idx].set_pressed_visual(false)
				_press_idx = -1
			if _drag_ghost != null:
				_drag_ghost.visible = false
	elif what == NOTIFICATION_EXIT_TREE:
		if _drag_ghost != null:
			_drag_ghost.visible = false


func _build_ui() -> void:
	# 顶部信息带：倒计时 + 五色核对 + 对手布阵状态
	_top_bar = BoxContainer.new()
	_top_bar.vertical = false
	_top_bar.add_theme_constant_override("separation", 12)
	add_child(_top_bar)

	_top_pair_row = HBoxContainer.new()
	_top_pair_row.add_theme_constant_override("separation", 10)
	_top_bar.add_child(_top_pair_row)

	# 倒计时胶囊
	_timer_pill = PanelContainer.new()
	_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff8db"), CandyTheme.COLOR_INK, 16, 3, 10, 3))
	_top_pair_row.add_child(_timer_pill)
	var timer_row := HBoxContainer.new()
	timer_row.add_theme_constant_override("separation", 8)
	_timer_pill.add_child(timer_row)
	_timer_caption = CandyTheme.make_label("剩余布阵时间", 14, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	timer_row.add_child(_timer_caption)
	_timer_label = CandyTheme.make_label("03:00", 26, CandyTheme.COLOR_INK, CandyTheme.FONT_SCORE_PATH)
	timer_row.add_child(_timer_label)

	# 五色计数条
	_count_panel = PanelContainer.new()
	_count_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_WARM_BORDER, 16, 2, 8, 2))
	_top_bar.add_child(_count_panel)
	_count_row = HBoxContainer.new()
	_count_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_count_row.add_theme_constant_override("separation", 14)
	_count_panel.add_child(_count_row)
	for c: String in TangdouProtocol.COLORS:
		var meta: Dictionary = CandyTheme.BEAN_META[c]
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 5)
		item.add_child(CandyTheme.make_texture_rect(CandyTheme.get_bean_tex(c), Vector2(24.0, 24.0)))
		var lbl := CandyTheme.make_label("%s 5" % str(meta.short), 14, meta.text, CandyTheme.FONT_BOLD_PATH)
		_count_labels[c] = lbl
		item.add_child(lbl)
		_count_row.add_child(item)

	# 对手秘密状态卡
	_opp_panel = PanelContainer.new()
	_opp_panel.custom_minimum_size.x = 350.0
	_opp_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_LAVENDER_BG, CandyTheme.COLOR_LAVENDER, 16, 3, 10, 3))
	_top_bar.add_child(_opp_panel)
	var opp_row := HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 8)
	_opp_panel.add_child(opp_row)
	opp_row.add_child(CandyTheme.make_texture_rect(CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY), Vector2(30.0, 30.0)))
	_opponent_status = CandyTheme.make_label("对手正在秘密布阵中…", 14, Color("4b2c85"), CandyTheme.FONT_BOLD_PATH)
	_opponent_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_opponent_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opp_row.add_child(_opponent_status)

	# 核心 5x5 顺序排布棋盘卡
	var board_card := PanelContainer.new()
	board_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 20, 3, 14, 5))
	add_child(board_card)

	var board_vbox := VBoxContainer.new()
	board_vbox.add_theme_constant_override("separation", 8)
	board_card.add_child(board_vbox)

	_guide_row = BoxContainer.new()
	_guide_row.vertical = false
	_guide_row.add_theme_constant_override("separation", 10)
	board_vbox.add_child(_guide_row)
	_guide_title = CandyTheme.make_label("你的 25 颗秘密糖豆队列（从 #1 队底开始被对方踢走，#25 为最后防线）", 15, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	_guide_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guide_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_guide_row.add_child(_guide_title)
	_status_hint = CandyTheme.make_label("拖拽糖豆插入目标位（其余自动顺移），或点击选中后再点目标位", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_MEDIUM_PATH)
	_status_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_guide_row.add_child(_status_hint)

	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 8)
	board_vbox.add_child(_grid)

	for i: int in TangdouProtocol.QUEUE_LENGTH:
		var slot: CandySlot = CandySlotType.new(i, false)
		slot.slot_pointer_down.connect(_on_slot_pointer_down)
		slot.slot_clicked.connect(_handle_slot_click)
		slot.slot_dropped.connect(_on_slot_dropped)
		_slots.append(slot)
		_grid.add_child(slot)

	# 底部工具栏 + 锁定主按钮
	_footer_box = BoxContainer.new()
	_footer_box.vertical = false
	_footer_box.add_theme_constant_override("separation", 10)
	add_child(_footer_box)

	_tools_flow = HFlowContainer.new()
	_tools_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tools_flow.add_theme_constant_override("h_separation", 8)
	_tools_flow.add_theme_constant_override("v_separation", 6)
	_footer_box.add_child(_tools_flow)

	var presets := [
		["随机打乱", "shuffle", Color("ffe7c2")],
		["五色交替", "rainbow", Color("e6f3ff")],
		["同色分段", "grouped", Color("e6faee")],
		["前后翻转", "reverse", Color("f3ecff")],
	]
	for item: Array in presets:
		var btn := Button.new()
		btn.text = str(item[0])
		CandyTheme.style_button(btn, item[2] as Color, CandyTheme.COLOR_INK, 14, 12, 14, 9)
		var kind := str(item[1])
		btn.pressed.connect(func() -> void: _apply_preset(kind))
		_preset_buttons.append(btn)
		_tools_flow.add_child(btn)

	_move_prev_btn = Button.new()
	_move_prev_btn.text = "前移一位"
	CandyTheme.style_button(_move_prev_btn, Color("fff3e0"), CandyTheme.COLOR_INK, 14, 12, 12, 9)
	_move_prev_btn.pressed.connect(func() -> void: _nudge_selected(-1))
	_tools_flow.add_child(_move_prev_btn)

	_move_next_btn = Button.new()
	_move_next_btn.text = "后移一位"
	CandyTheme.style_button(_move_next_btn, Color("fff3e0"), CandyTheme.COLOR_INK, 14, 12, 12, 9)
	_move_next_btn.pressed.connect(func() -> void: _nudge_selected(1))
	_tools_flow.add_child(_move_next_btn)

	_footer_spacer = Control.new()
	_footer_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_spacer.visible = false
	_footer_box.add_child(_footer_spacer)

	_lock_btn = Button.new()
	_lock_btn.name = "LockPrepButton"
	_lock_btn.text = "锁定我的糖豆排布"
	_lock_btn.custom_minimum_size = Vector2(220.0, 48.0)
	CandyTheme.style_button(_lock_btn, CandyTheme.COLOR_MINT, Color.WHITE, 17, 15, 22, 10)
	_lock_btn.pressed.connect(_on_lock_pressed)
	_footer_box.add_child(_lock_btn)

	# 顶层浮起拖拽糖豆卡（top_level=true，不占用 VBox 布局空间，结构与 CandySlot._visual_card 完全一致以实现松手零跳变衔接）
	_drag_ghost = PanelContainer.new()
	_drag_ghost.top_level = true
	_drag_ghost.z_index = 100
	_drag_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_ghost.visible = false
	add_child(_drag_ghost)

	_drag_ghost_vbox = VBoxContainer.new()
	_drag_ghost_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_drag_ghost_vbox.add_theme_constant_override("separation", 2)
	_drag_ghost_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_ghost.add_child(_drag_ghost_vbox)

	_drag_ghost_idx_label = CandyTheme.make_label("", 12, Color("c45400"), CandyTheme.FONT_BOLD_PATH)
	_drag_ghost_idx_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drag_ghost_idx_label.custom_minimum_size = Vector2(0.0, 17.0)
	_drag_ghost_idx_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_drag_ghost_idx_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_ghost_vbox.add_child(_drag_ghost_idx_label)

	_drag_ghost_icon = CandyTheme.make_texture_rect(CandyTheme.get_bean_tex("red"), Vector2(72.0, 52.0))
	_drag_ghost_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_drag_ghost_vbox.add_child(_drag_ghost_icon)


func set_portrait_layout(portrait: bool) -> void:
	var orientation_changed := (portrait != _portrait)
	if orientation_changed and _is_dragging:
		_cancel_drag(true, false)
	if orientation_changed:
		_cancel_all_slot_anims()
	_portrait = portrait
	add_theme_constant_override("separation", 6 if portrait else 10)
	_top_bar.vertical = portrait
	_top_bar.add_theme_constant_override("separation", 6 if portrait else 12)
	# 竖屏时将对手状态卡放进顶部第一行与倒计时并排，五色核对条独立占第二行
	if portrait:
		if _opp_panel.get_parent() != _top_pair_row:
			_opp_panel.reparent(_top_pair_row)
		_opp_panel.custom_minimum_size.x = 0.0
		_opp_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_count_row.add_theme_constant_override("separation", 8)
		_timer_label.add_theme_font_size_override("font_size", 22)
		_guide_row.vertical = true
		_guide_row.add_theme_constant_override("separation", 2)
		_guide_title.text = "我的 25 颗秘密糖豆（#1 队底先被踢 → #25 最后防线）"
		_guide_title.add_theme_font_size_override("font_size", 13)
		_status_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_status_hint.add_theme_font_size_override("font_size", 12)
		_grid.add_theme_constant_override("h_separation", 5)
		_grid.add_theme_constant_override("v_separation", 5)
		_footer_box.vertical = true
		_footer_box.add_theme_constant_override("separation", 6)
		_tools_flow.alignment = FlowContainer.ALIGNMENT_CENTER
		for b: Button in _preset_buttons + [_move_prev_btn, _move_next_btn]:
			b.custom_minimum_size.x = 158.0
		_lock_btn.custom_minimum_size = Vector2(0.0, 48.0)
		_lock_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		if _opp_panel.get_parent() != _top_bar:
			_opp_panel.reparent(_top_bar)
		_opp_panel.custom_minimum_size.x = 350.0
		_opp_panel.size_flags_horizontal = Control.SIZE_FILL
		_count_row.add_theme_constant_override("separation", 14)
		_timer_label.add_theme_font_size_override("font_size", 26)
		_guide_row.vertical = false
		_guide_row.add_theme_constant_override("separation", 10)
		_guide_title.text = "你的 25 颗秘密糖豆队列（从 #1 队底开始被对方踢走，#25 为最后防线）"
		_guide_title.add_theme_font_size_override("font_size", 15)
		_status_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
		_status_hint.add_theme_font_size_override("font_size", 13)
		_grid.add_theme_constant_override("h_separation", 10)
		_grid.add_theme_constant_override("v_separation", 8)
		_footer_box.vertical = false
		_footer_box.add_theme_constant_override("separation", 10)
		_tools_flow.alignment = FlowContainer.ALIGNMENT_BEGIN
		for b: Button in _preset_buttons + [_move_prev_btn, _move_next_btn]:
			b.custom_minimum_size.x = 0.0
		_lock_btn.custom_minimum_size = Vector2(220.0, 48.0)
		_lock_btn.size_flags_horizontal = Control.SIZE_FILL
	for slot: CandySlot in _slots:
		slot.set_mobile_compact(portrait)


func apply_state(snapshot: Dictionary, my_role: String) -> void:
	_is_spectator = (my_role == "spectator")
	var prep: Dictionary = snapshot.get("prep", {})
	var match_num := int(snapshot.get("match_number", 0))
	var remaining_ms := int(prep.get("remaining_ms", 180000))
	var timer_paused := bool(prep.get("timer_paused", not bool(snapshot.get("both_connected", true))))
	_timer_label.text = CandyTheme.format_ms(remaining_ms)
	var urgent := (not timer_paused) and remaining_ms <= 30000
	if timer_paused:
		_timer_caption.text = "布阵已暂停"
		_timer_caption.add_theme_color_override("font_color", CandyTheme.COLOR_GOLD_DARK)
		_timer_label.add_theme_color_override("font_color", CandyTheme.COLOR_GOLD_DARK)
		_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("f4efe8"), CandyTheme.COLOR_GOLD_DARK, 16, 3, 10, 3))
	elif urgent:
		_timer_caption.text = "剩余布阵时间"
		_timer_caption.add_theme_color_override("font_color", Color("d32f2f"))
		_timer_label.add_theme_color_override("font_color", Color("d32f2f"))
		_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffe2df"), Color("d32f2f"), 16, 3, 10, 3))
	else:
		_timer_caption.text = "剩余布阵时间"
		_timer_caption.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
		_timer_label.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
		_timer_pill.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff8db"), CandyTheme.COLOR_INK, 16, 3, 10, 3))

	var players: Dictionary = snapshot.get("players", {})
	var opp_role := "p2" if my_role == "p1" else "p1"
	var opp: Dictionary = players.get(opp_role, {})
	var opp_name := CandyTheme.clean_name(str(opp.get("name", "对手")), "对手")
	if _is_spectator:
		var p1_locked := bool(players.get("p1", {}).get("arrangement_locked", false))
		var p2_locked := bool(players.get("p2", {}).get("arrangement_locked", false))
		_opponent_status.text = "观战视角（保密）：玩家1 %s · 玩家2 %s" % ["已锁阵" if p1_locked else "布阵中", "已锁阵" if p2_locked else "布阵中"]
	else:
		if not bool(opp.get("connected", true)):
			_opponent_status.text = "%s 暂时掉线，布阵计时已暂停…" % opp_name
		elif bool(opp.get("arrangement_locked", false)):
			_opponent_status.text = "%s 已锁定排布，等你开战！" % opp_name
		else:
			var edits := int(opp.get("arrangement_edits", 0))
			_opponent_status.text = "%s 正在秘密布阵…（已调整 %d 次）" % [opp_name, edits]

	_locked = bool(prep.get("your_locked", false))
	var server_queue: Array = prep.get("your_queue", [])
	# 若本局切换、锁阵或切换为观战，先干净收尾当前拖拽
	var needs_sync := (not _is_spectator) and (_initialized_match != match_num or _queue.size() != TangdouProtocol.QUEUE_LENGTH)
	if _is_dragging and (_locked or _is_spectator or needs_sync):
		_cancel_drag(not (_locked or needs_sync), false)

	# 首次进入本局或服务器返回队列而本地为空时同步队列
	if needs_sync:
		_cancel_all_slot_anims()
		_initialized_match = match_num
		_selected_idx = -1
		_queue.clear()
		for item: Variant in server_queue:
			_queue.append(str(item))
		if _queue.size() != TangdouProtocol.QUEUE_LENGTH:
			for c: String in TangdouProtocol.make_preset_arrangement("shuffle"):
				_queue.append(c)

	_refresh_board()


func _process(delta: float) -> void:
	if not _is_dragging:
		return
	if not is_visible_in_tree() or _locked or _is_spectator:
		_cancel_drag(true, false)
		return
	if _drag_ghost == null or not _drag_ghost.visible:
		return

	var target_offset := Vector2(0.0, -14.0 if _portrait else -6.0)
	var offset_alpha := 1.0 - exp(-18.0 * delta)
	_drag_grab_offset = _drag_grab_offset.lerp(target_offset, offset_alpha)

	var desired_pos := _drag_pointer_pos - _drag_ghost.size * 0.5 + _drag_grab_offset
	var vp_size := get_viewport_rect().size
	if vp_size.x > 0.0 and vp_size.y > 0.0:
		var max_x := maxf(6.0, vp_size.x - _drag_ghost.size.x - 6.0)
		var max_y := maxf(6.0, vp_size.y - _drag_ghost.size.y - 6.0)
		desired_pos.x = clampf(desired_pos.x, 6.0, max_x)
		desired_pos.y = clampf(desired_pos.y, 6.0, max_y)
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		_drag_ghost.global_position = desired_pos
		_drag_ghost.rotation = 0.0
		return

	var follow_alpha := 1.0 - exp(-32.0 * delta)
	_drag_ghost.global_position = _drag_ghost.global_position.lerp(desired_pos, follow_alpha)

	var vx := (_drag_pointer_pos.x - _drag_prev_pointer_x) / maxf(delta, 0.008)
	_drag_prev_pointer_x = _drag_pointer_pos.x
	var target_tilt := clampf(vx * 0.00011, -0.10, 0.10)
	_drag_tilt_rad = lerpf(_drag_tilt_rad, target_tilt, 1.0 - exp(-14.0 * delta))
	_drag_ghost.rotation = _drag_tilt_rad


func _input(event: InputEvent) -> void:
	if _press_idx < 0 and not _is_dragging:
		return
	if not is_visible_in_tree() or _locked or _is_spectator:
		if _is_dragging:
			_cancel_drag(true, false)
		elif _press_idx >= 0 and _press_idx < _slots.size():
			_slots[_press_idx].set_pressed_visual(false)
			_press_idx = -1
		return

	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var pos: Vector2 = motion.global_position
		var left_down: bool = (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
		if not _is_dragging:
			if not left_down:
				if _press_idx >= 0 and _press_idx < _slots.size():
					_slots[_press_idx].set_pressed_visual(false)
				_press_idx = -1
				return
			var threshold := DRAG_THRESHOLD_MOBILE_PX if _portrait else DRAG_THRESHOLD_DESKTOP_PX
			if pos.distance_to(_press_global_pos) >= threshold:
				_drag_started_by_pointer = true
				_begin_drag(_press_idx, pos)
				get_viewport().set_input_as_handled()
		else:
			if not _drag_started_by_pointer:
				return
			if not left_down:
				# 若在浏览器窗口外松开左键再移回画布，自动完成落位避免卡住拖拽态
				_finish_drag()
				get_viewport().set_input_as_handled()
				return
			_update_drag(pos)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			if _is_dragging:
				_finish_drag()
				get_viewport().set_input_as_handled()
			else:
				var clicked_idx := _press_idx
				if clicked_idx >= 0 and clicked_idx < _slots.size():
					_slots[clicked_idx].set_pressed_visual(false)
				_press_idx = -1
				var rel_pos: Vector2 = event.global_position
				if clicked_idx >= 0 and clicked_idx < _slots.size():
					var slot_rect := _slots[clicked_idx].get_global_rect().grow(14.0)
					if slot_rect.has_point(rel_pos) or rel_pos.distance_to(_press_global_pos) <= 24.0:
						_handle_slot_click(clicked_idx)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and _is_dragging:
			_cancel_drag(true, true)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and _is_dragging:
		_cancel_drag(true, true)
		get_viewport().set_input_as_handled()


func _refresh_board() -> void:
	var counts := {"red": 0, "green": 0, "blue": 0, "yellow": 0, "brown": 0}
	for i: int in _slots.size():
		var slot: CandySlot = _slots[i]
		var tag := ""
		if i == 0:
			tag = "队底"
		elif i == TangdouProtocol.QUEUE_LENGTH - 1:
			tag = "队尾"
		slot.set_suppress_hover(_is_dragging)
		if _is_spectator:
			slot.set_drag_placeholder(false)
			slot.configure(i, "mystery", false, tag)
		else:
			var color_id := _queue[i] if i < _queue.size() else "red"
			if counts.has(color_id):
				counts[color_id] += 1
			slot.configure(i, color_id, not _locked, tag)
			if _is_dragging and i == _drag_current_idx:
				slot.set_drag_placeholder(true, _drag_color_id)
			else:
				slot.set_drag_placeholder(false)
				slot.set_selected(i == _selected_idx and not _locked and not _is_dragging)

	for c: String in TangdouProtocol.COLORS:
		var meta: Dictionary = CandyTheme.BEAN_META[c]
		var lbl: Label = _count_labels[c]
		lbl.text = "%s %d" % [str(meta.short), int(counts[c])] if not _is_spectator else "%s 5" % str(meta.short)

	var editable := (not _locked) and (not _is_spectator) and (not _is_dragging)
	for btn: Button in _preset_buttons:
		btn.disabled = not editable
	_move_prev_btn.disabled = not (editable and _selected_idx > 0)
	_move_next_btn.disabled = not (editable and _selected_idx >= 0 and _selected_idx < _queue.size() - 1)

	if _is_spectator:
		_lock_btn.visible = false
		_status_hint.text = "观战模式下双方糖豆排布同样严格保密，将在终局一同揭晓"
	else:
		_lock_btn.visible = true
		if _locked:
			_lock_btn.text = "解锁重新调整"
			CandyTheme.style_button(_lock_btn, CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 16, 15, 22, 10)
			_status_hint.text = "排布已锁定！双方都锁定后将立即进入猜拳定先手"
		else:
			_lock_btn.text = "锁定我的糖豆排布"
			CandyTheme.style_button(_lock_btn, CandyTheme.COLOR_MINT, Color.WHITE, 17, 15, 22, 10)
			if _is_dragging and _drag_current_idx >= 0:
				var bean_name := str(CandyTheme.BEAN_META.get(_drag_color_id, {}).get("name", "糖豆"))
				_status_hint.text = "正在拖动%s：松手插入 #%d（其余糖豆自动顺移）" % [bean_name, _drag_current_idx + 1]
			elif _selected_idx >= 0:
				_status_hint.text = "已选中 #%d，点击目标位插入并顺移，或点下方前移/后移" % (_selected_idx + 1)
			else:
				_status_hint.text = "拖拽糖豆插入目标位（其余自动顺移），或点击选中后再点目标位"


func _on_slot_pointer_down(index: int, global_pos: Vector2) -> void:
	if _locked or _is_spectator:
		return
	if index < 0 or index >= _queue.size():
		return
	AudioDirector.unlock_audio()
	if _is_dragging:
		_cancel_drag(true, false)
	_press_idx = index
	_press_global_pos = global_pos
	_drag_pointer_pos = global_pos
	_drag_prev_pointer_x = global_pos.x
	_slots[index].set_pressed_visual(true)


func _begin_drag(from_idx: int, pointer_pos: Vector2) -> void:
	if _locked or _is_spectator or from_idx < 0 or from_idx >= _queue.size():
		return
	_is_dragging = true
	_drag_origin_idx = from_idx
	_drag_current_idx = from_idx
	_drag_color_id = _queue[from_idx]
	_drag_start_queue = _queue.duplicate()
	_drag_pointer_pos = pointer_pos
	_drag_prev_pointer_x = pointer_pos.x
	_drag_tilt_rad = 0.0
	_drag_shift_count = 0
	_selected_idx = -1

	var origin_slot := _slots[from_idx]
	origin_slot.set_pressed_visual(false)
	var slot_rect := origin_slot.get_global_rect()
	_drag_grab_offset = slot_rect.get_center() - pointer_pos

	_configure_drag_ghost(origin_slot, _drag_color_id)
	_drag_ghost.global_position = slot_rect.position
	_drag_ghost.rotation = 0.0
	_drag_ghost.visible = true

	if _drag_ghost_scale_tween != null and _drag_ghost_scale_tween.is_valid():
		_drag_ghost_scale_tween.kill()
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		_drag_ghost.scale = Vector2(1.04, 1.04)
	else:
		_drag_ghost.scale = Vector2(0.98, 0.98)
		_drag_ghost_scale_tween = create_tween()
		_drag_ghost_scale_tween.tween_property(_drag_ghost, "scale", Vector2(1.08, 1.08), 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	AudioDirector.play_cue("bean.pop", 1.06)
	_refresh_board()
	_update_drag(pointer_pos)


func _configure_drag_ghost(ref_slot: CandySlot, color_id: String) -> void:
	var meta: Dictionary = CandyTheme.BEAN_META.get(color_id, {})
	var bg: Color = meta.get("bg", CandyTheme.COLOR_CREAM) as Color
	var pad := ref_slot.get_card_pad()
	var radius := ref_slot.get_card_radius()
	var box := CandyTheme.make_panel(bg.lightened(0.03), CandyTheme.COLOR_INK, radius, 3, pad, 10)
	box.shadow_size = 8
	box.shadow_color = Color(0.235, 0.149, 0.094, 0.28)
	_drag_ghost.add_theme_stylebox_override("panel", box)
	_drag_ghost.size = ref_slot.size
	_drag_ghost.pivot_offset = ref_slot.size * 0.5
	_drag_ghost_vbox.add_theme_constant_override("separation", 1 if _portrait else 2)
	_drag_ghost_idx_label.custom_minimum_size = Vector2(0.0, ref_slot.get_header_spacer_height())
	_drag_ghost_idx_label.add_theme_font_size_override("font_size", 11 if _portrait else 12)
	_update_drag_ghost_badge()
	_drag_ghost_icon.custom_minimum_size = ref_slot.get_icon_size()
	_drag_ghost_icon.texture = CandyTheme.get_bean_tex(color_id)


func _update_drag_ghost_badge() -> void:
	if _drag_ghost_idx_label == null:
		return
	if _drag_current_idx == 0:
		_drag_ghost_idx_label.text = "→ #1 队底"
	elif _drag_current_idx == TangdouProtocol.QUEUE_LENGTH - 1:
		_drag_ghost_idx_label.text = "→ #%d 队尾" % (_drag_current_idx + 1)
	else:
		_drag_ghost_idx_label.text = "→ #%d" % (_drag_current_idx + 1)


func _update_drag(pointer_pos: Vector2) -> void:
	if not _is_dragging:
		return
	_drag_pointer_pos = pointer_pos
	var target_idx := _find_drop_target_index(pointer_pos)
	if target_idx >= 0 and target_idx != _drag_current_idx:
		_shift_drag_placeholder_to(target_idx)


func _find_drop_target_index(pointer_pos: Vector2) -> int:
	var inset := 2.0 if _portrait else 4.0
	for i: int in _slots.size():
		var rect := _slots[i].get_global_rect()
		if rect.size.x > inset * 2.0 and rect.size.y > inset * 2.0:
			rect = rect.grow(-inset)
		if rect.has_point(pointer_pos):
			return i

	# 指针落在槽位间隙或边缘 4px 缓冲带时保持当前占位，消除抖动
	var grid_rect := _grid.get_global_rect()
	if grid_rect.has_point(pointer_pos):
		return _drag_current_idx

	# 若快速拖出棋盘边缘少许，则吸附到最近的边缘槽位，让拖到 #1 / #5 / #25 更顺手
	if grid_rect.grow(64.0).has_point(pointer_pos):
		var best_idx := _drag_current_idx
		var best_dist_sq := INF
		for i: int in _slots.size():
			var d_sq := _slots[i].get_global_rect().get_center().distance_squared_to(pointer_pos)
			if d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best_idx = i
		return best_idx

	return _drag_current_idx


func _shift_drag_placeholder_to(target_idx: int) -> void:
	if not _is_dragging or target_idx < 0 or target_idx >= _queue.size() or target_idx == _drag_current_idx:
		return

	var old_visual_pos := _snapshot_slot_visual_positions()
	var from_idx := _drag_current_idx
	var moved := _queue[from_idx]
	_queue.remove_at(from_idx)
	_queue.insert(target_idx, moved)
	_drag_current_idx = target_idx
	_update_drag_ghost_badge()

	_refresh_board()
	_animate_shifted_range(from_idx, target_idx, old_visual_pos)

	_drag_shift_count += 1
	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_shift_sfx_ms >= SHIFT_SFX_COOLDOWN_MS:
		_last_shift_sfx_ms = now_ms
		var pitch := clampf(0.98 + float(_drag_shift_count % 8) * 0.025, 0.98, 1.18)
		AudioDirector.play_cue("bean.pop", pitch)


func _finish_drag() -> void:
	if not _is_dragging:
		return
	var ghost_pos := _drag_ghost.global_position
	var ghost_scale := _drag_ghost.scale
	var ghost_rot := _drag_ghost.rotation
	if _drag_ghost_scale_tween != null and _drag_ghost_scale_tween.is_valid():
		_drag_ghost_scale_tween.kill()
	_drag_ghost.visible = false

	var landed_idx := _drag_current_idx
	var changed := (_queue != _drag_start_queue)

	_is_dragging = false
	_drag_started_by_pointer = false
	_press_idx = -1
	_drag_origin_idx = -1
	_drag_current_idx = -1
	_drag_color_id = ""
	_drag_start_queue.clear()

	_refresh_board()
	if landed_idx >= 0 and landed_idx < _slots.size():
		_slots[landed_idx].play_slide_from_global(ghost_pos, 0.0, ghost_scale, ghost_rot, true, 26)

	AudioDirector.play_cue("bean.pop", 1.14 if changed else 0.94)
	if changed:
		arrangement_updated.emit(_queue.duplicate())


func _cancel_drag(restore_queue: bool = true, animate_back: bool = true) -> void:
	if not _is_dragging:
		return
	var ghost_pos := _drag_ghost.global_position
	var ghost_scale := _drag_ghost.scale
	var ghost_rot := _drag_ghost.rotation
	if _drag_ghost_scale_tween != null and _drag_ghost_scale_tween.is_valid():
		_drag_ghost_scale_tween.kill()
	_drag_ghost.visible = false

	var old_visual_pos := _snapshot_slot_visual_positions()
	var origin_idx := _drag_origin_idx
	var current_idx := _drag_current_idx

	if restore_queue and _drag_start_queue.size() == TangdouProtocol.QUEUE_LENGTH:
		_queue = _drag_start_queue.duplicate()

	_is_dragging = false
	_drag_started_by_pointer = false
	_press_idx = -1
	_drag_origin_idx = -1
	_drag_current_idx = -1
	_drag_color_id = ""
	_drag_start_queue.clear()

	_refresh_board()
	if animate_back and restore_queue and origin_idx >= 0 and origin_idx < _slots.size():
		if current_idx >= 0 and current_idx != origin_idx:
			_animate_shifted_range(current_idx, origin_idx, old_visual_pos)
		_slots[origin_idx].play_slide_from_global(ghost_pos, 0.0, ghost_scale, ghost_rot, true, 26)
		AudioDirector.play_cue("bean.pop", 0.90)


func _handle_slot_click(index: int) -> void:
	if _locked or _is_spectator or _is_dragging:
		return
	if index < 0 or index >= _queue.size():
		return
	AudioDirector.unlock_audio()
	if _selected_idx < 0:
		_selected_idx = index
		AudioDirector.play_cue("bean.pop", 1.05)
		_slots[index].play_pop_anim()
		_refresh_board()
	elif _selected_idx == index:
		_selected_idx = -1
		AudioDirector.play_cue("bean.pop", 0.92)
		_refresh_board()
	else:
		var from_idx := _selected_idx
		_selected_idx = -1
		move_bean(from_idx, index)


func _on_slot_dropped(from_idx: int, to_idx: int) -> void:
	if _locked or _is_spectator:
		return
	AudioDirector.unlock_audio()
	_selected_idx = -1
	move_bean(from_idx, to_idx)


## 将 from_idx 处的糖豆移动到 to_idx，中间所有糖豆依次前移或后退补位，并触发平滑 FLIP 滑移动画
func move_bean(from_idx: int, to_idx: int, keep_selected: bool = false) -> void:
	if _locked or _is_spectator:
		return
	if from_idx < 0 or to_idx < 0 or from_idx >= _queue.size() or to_idx >= _queue.size() or from_idx == to_idx:
		return

	var old_visual_pos := _snapshot_slot_visual_positions()
	var moved := _queue[from_idx]
	_queue.remove_at(from_idx)
	_queue.insert(to_idx, moved)
	if keep_selected:
		_selected_idx = to_idx

	_refresh_board()
	_animate_shifted_range(from_idx, to_idx, old_visual_pos)
	_slots[to_idx].play_slide_from_global(old_visual_pos[from_idx], 0.0, Vector2(1.06, 1.06), 0.0, true, 26)
	AudioDirector.play_cue("bean.pop", 1.12)
	arrangement_updated.emit(_queue.duplicate())


func _snapshot_slot_visual_positions() -> Array[Vector2]:
	var positions: Array[Vector2] = []
	positions.resize(_slots.size())
	for i: int in _slots.size():
		positions[i] = _slots[i].get_card_visual_global_pos()
	return positions


func _animate_shifted_range(from_idx: int, to_idx: int, old_visual_pos: Array[Vector2]) -> void:
	if from_idx < to_idx:
		# 豆子向后插：from_idx..to_idx-1 的糖豆依次向前补位（new_i 来自 old_i = new_i + 1）
		var step := 0
		for new_i: int in range(from_idx, to_idx):
			var old_i := new_i + 1
			var delay := minf(float(step) * SHIFT_STAGGER_SEC, SHIFT_STAGGER_MAX_SEC)
			_slots[new_i].play_slide_from_global(old_visual_pos[old_i], delay, Vector2.ONE, 0.0, false, 20)
			step += 1
	elif from_idx > to_idx:
		# 豆子向前插：to_idx+1..from_idx 的糖豆依次向后退位（new_i 来自 old_i = new_i - 1）
		var step := 0
		for new_i: int in range(from_idx, to_idx, -1):
			var old_i := new_i - 1
			var delay := minf(float(step) * SHIFT_STAGGER_SEC, SHIFT_STAGGER_MAX_SEC)
			_slots[new_i].play_slide_from_global(old_visual_pos[old_i], delay, Vector2.ONE, 0.0, false, 20)
			step += 1


func _cancel_all_slot_anims() -> void:
	for slot: CandySlot in _slots:
		slot.cancel_slide_anim()


func _nudge_selected(delta_idx: int) -> void:
	if _locked or _is_spectator or _is_dragging or _selected_idx < 0:
		return
	var target := _selected_idx + delta_idx
	if target < 0 or target >= _queue.size():
		return
	move_bean(_selected_idx, target, true)


func _apply_preset(kind: String) -> void:
	if _locked or _is_spectator or _is_dragging:
		return
	AudioDirector.unlock_audio()
	_cancel_all_slot_anims()
	if kind == "reverse":
		_queue.reverse()
	else:
		var preset := TangdouProtocol.make_preset_arrangement(kind)
		_queue.clear()
		for c: String in preset:
			_queue.append(c)
	_selected_idx = -1
	AudioDirector.play_cue("bean.pop", 1.0)
	_refresh_board()
	arrangement_updated.emit(_queue.duplicate())


func _on_lock_pressed() -> void:
	if _is_spectator:
		return
	if _is_dragging:
		_finish_drag()
	AudioDirector.unlock_audio()
	var next_lock := not _locked
	AudioDirector.play_cue("ui.confirm" if next_lock else "ui.cancel")
	arrangement_lock_toggled.emit(next_lock, _queue.duplicate())
