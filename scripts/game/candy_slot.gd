class_name CandySlot
extends PanelContainer

signal slot_clicked(index: int)
signal slot_pointer_down(index: int, global_pos: Vector2)
signal slot_dropped(from_index: int, to_index: int)

var slot_index: int = 0
var color_id: String = ""
var interactive: bool = true
var selected: bool = false
var highlight_mode: String = "normal" # normal | selected | target | kicked | empty | mystery | drag_placeholder

var _host: Control
var _socket_panel: PanelContainer
var _socket_vbox: VBoxContainer
var _socket_top_spacer: Control
var _socket_preview_icon: TextureRect
var _visual_card: PanelContainer
var _card_vbox: VBoxContainer
var _card_top_spacer: Control
var _icon: TextureRect
var _header_margin: MarginContainer
var _header_vbox: VBoxContainer
var _top_row: HBoxContainer
var _header_icon_spacer: Control
var _index_label: Label
var _tag_label: Label

var _hovered := false
var _pressed_visual := false
var _suppress_hover := false
var _compact := false
var _mobile_compact := false
var _placeholder_color_id := ""

var _move_tween: Tween
var _scale_tween: Tween
var _socket_pulse_tween: Tween


func _init(p_index: int = 0, p_compact: bool = false) -> void:
	slot_index = p_index
	_compact = p_compact
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(54.0, 50.0) if _compact else Vector2(106.0, 74.0)

	# 外层 PanelContainer 仅承担网格占位，自身透明无内边距，避免影响内部卡片自由滑移
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	_host = Control.new()
	_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_host)

	# 1. 拖拽插入时的暖色占位槽（固定在网格槽内）
	_socket_panel = PanelContainer.new()
	_socket_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_socket_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_socket_panel.visible = false
	_host.add_child(_socket_panel)

	_socket_vbox = VBoxContainer.new()
	_socket_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_socket_vbox.add_theme_constant_override("separation", 1 if _compact else 2)
	_socket_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_socket_panel.add_child(_socket_vbox)

	_socket_top_spacer = Control.new()
	_socket_top_spacer.custom_minimum_size = Vector2(0.0, _expected_header_height())
	_socket_top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_socket_vbox.add_child(_socket_top_spacer)

	_socket_preview_icon = CandyTheme.make_texture_rect(
		CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY),
		_expected_icon_size()
	)
	_socket_preview_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_socket_preview_icon.modulate = Color(1.0, 1.0, 1.0, 0.30)
	_socket_vbox.add_child(_socket_preview_icon)

	# 2. 可自由滑移的糖豆卡片层（不归 BoxContainer 管辖，可随时做 60fps 连续 FLIP 位移动画）
	_visual_card = PanelContainer.new()
	_visual_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.add_child(_visual_card)

	_card_vbox = VBoxContainer.new()
	_card_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_card_vbox.add_theme_constant_override("separation", 1 if _compact else 2)
	_card_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_visual_card.add_child(_card_vbox)

	_card_top_spacer = Control.new()
	_card_top_spacer.custom_minimum_size = Vector2(0.0, _expected_header_height())
	_card_top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_vbox.add_child(_card_top_spacer)

	_icon = CandyTheme.make_texture_rect(
		CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY),
		_expected_icon_size()
	)
	_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_card_vbox.add_child(_icon)

	# 3. 固定不动的槽位序号层（#1 队底 .. #25 队尾），保证顺移时编号始终锚定在各自槽位
	_header_margin = MarginContainer.new()
	_header_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_header_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_margin.z_index = 2
	_host.add_child(_header_margin)

	_header_vbox = VBoxContainer.new()
	_header_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_header_vbox.add_theme_constant_override("separation", 1 if _compact else 2)
	_header_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_margin.add_child(_header_vbox)

	_top_row = HBoxContainer.new()
	_top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_row.add_theme_constant_override("separation", 3)
	_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_vbox.add_child(_top_row)

	_index_label = CandyTheme.make_label("#%d" % (slot_index + 1), 10 if _compact else 12, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	_top_row.add_child(_index_label)

	_tag_label = CandyTheme.make_label("", 10 if _compact else 11, CandyTheme.COLOR_CORAL, CandyTheme.FONT_BOLD_PATH)
	_tag_label.visible = false
	_top_row.add_child(_tag_label)

	_header_icon_spacer = Control.new()
	_header_icon_spacer.custom_minimum_size = _expected_icon_size()
	_header_icon_spacer.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_header_icon_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_vbox.add_child(_header_icon_spacer)

	_host.resized.connect(_sync_card_geometry)
	_top_row.resized.connect(_sync_header_spacer)

	mouse_entered.connect(func() -> void:
		_hovered = true
		if not _suppress_hover:
			_refresh_style()
	)
	mouse_exited.connect(func() -> void:
		_hovered = false
		if not _suppress_hover:
			_refresh_style()
	)
	_refresh_style()


func _expected_icon_size() -> Vector2:
	if _mobile_compact:
		return Vector2(32.0, 24.0) if _compact else Vector2(46.0, 36.0)
	return Vector2(44.0, 34.0) if _compact else Vector2(72.0, 52.0)


func _expected_header_height() -> float:
	if _mobile_compact:
		return 13.0 if _compact else 16.0
	return 14.0 if _compact else 17.0


func _sync_card_geometry() -> void:
	if _visual_card == null or _host == null:
		return
	_visual_card.size = _host.size
	_visual_card.pivot_offset = _host.size * 0.5
	_sync_header_spacer()


func _sync_header_spacer() -> void:
	var h := maxf(_top_row.size.y, _expected_header_height())
	_card_top_spacer.custom_minimum_size.y = h
	_socket_top_spacer.custom_minimum_size.y = h


func set_mobile_compact(enabled: bool) -> void:
	if _mobile_compact == enabled:
		return
	_mobile_compact = enabled
	var icon_sz := _expected_icon_size()
	var sep := (0 if _compact else 1) if _mobile_compact else (1 if _compact else 2)
	if _mobile_compact:
		custom_minimum_size = Vector2(56.0, 38.0) if _compact else Vector2(68.0, 58.0)
		_index_label.add_theme_font_size_override("font_size", 9 if _compact else 11)
		_tag_label.add_theme_font_size_override("font_size", 9 if _compact else 10)
	else:
		custom_minimum_size = Vector2(54.0, 50.0) if _compact else Vector2(106.0, 74.0)
		_index_label.add_theme_font_size_override("font_size", 10 if _compact else 12)
		_tag_label.add_theme_font_size_override("font_size", 10 if _compact else 11)
	_icon.custom_minimum_size = icon_sz
	_socket_preview_icon.custom_minimum_size = icon_sz
	_header_icon_spacer.custom_minimum_size = icon_sz
	_card_vbox.add_theme_constant_override("separation", sep)
	_header_vbox.add_theme_constant_override("separation", sep)
	_socket_vbox.add_theme_constant_override("separation", sep)
	_sync_header_spacer()
	_refresh_style()


func configure(p_index: int, p_color_id: String, p_interactive: bool = true, p_tag: String = "") -> void:
	slot_index = p_index
	color_id = p_color_id
	interactive = p_interactive
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if interactive else Control.CURSOR_ARROW
	_index_label.text = "#%d" % (slot_index + 1)
	if p_tag.is_empty():
		_tag_label.visible = false
	else:
		_tag_label.text = p_tag
		_tag_label.visible = true
	if p_color_id.is_empty():
		_icon.visible = false
		highlight_mode = "empty"
	elif p_color_id == "mystery":
		_icon.visible = true
		_icon.texture = CandyTheme.get_tex(CandyTheme.TEX_BEAN_MYSTERY)
		highlight_mode = "mystery"
	else:
		_icon.visible = true
		_icon.texture = CandyTheme.get_bean_tex(p_color_id)
		if highlight_mode in ["empty", "mystery", "drag_placeholder"]:
			highlight_mode = "normal"
	_refresh_style()


func set_selected(value: bool) -> void:
	selected = value
	if selected:
		highlight_mode = "selected"
	elif highlight_mode == "selected":
		highlight_mode = "normal"
	_refresh_style()


func set_highlight_mode(mode: String) -> void:
	highlight_mode = mode
	selected = (mode == "selected")
	_refresh_style()


func set_drag_placeholder(active: bool, preview_color_id: String = "") -> void:
	if active:
		_placeholder_color_id = preview_color_id
		highlight_mode = "drag_placeholder"
		selected = false
		if not preview_color_id.is_empty():
			_socket_preview_icon.texture = CandyTheme.get_bean_tex(preview_color_id)
			_socket_preview_icon.visible = true
		else:
			_socket_preview_icon.visible = false
		cancel_slide_anim()
		_start_socket_pulse()
	else:
		_stop_socket_pulse()
		if highlight_mode == "drag_placeholder":
			highlight_mode = "normal"
	_refresh_style()


func set_suppress_hover(suppressed: bool) -> void:
	if _suppress_hover == suppressed:
		return
	_suppress_hover = suppressed
	if suppressed:
		_pressed_visual = false
	_refresh_style()


func set_pressed_visual(pressed: bool) -> void:
	if _pressed_visual == pressed:
		return
	_pressed_visual = pressed
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	if _scale_tween != null and _scale_tween.is_valid():
		_scale_tween.kill()
	_visual_card.pivot_offset = _visual_card.size * 0.5
	_scale_tween = create_tween()
	_scale_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_scale_tween.tween_property(_visual_card, "scale", Vector2(0.95, 0.95) if pressed else Vector2.ONE, 0.08)


func get_card_visual_global_pos() -> Vector2:
	return _visual_card.global_position


func get_card_rest_global_pos() -> Vector2:
	return _host.global_position


func get_icon_size() -> Vector2:
	return _expected_icon_size()


func get_header_spacer_height() -> float:
	return maxf(_top_row.size.y, _expected_header_height())


func get_card_pad() -> int:
	return (2 if _compact else 4) if _mobile_compact else (4 if _compact else 6)


func get_card_radius() -> int:
	return (9 if _compact else 11) if _mobile_compact else (12 if _compact else 14)


func play_slide_from_global(
	from_global: Vector2,
	delay: float = 0.0,
	from_scale: Vector2 = Vector2.ONE,
	from_rotation: float = 0.0,
	settle_bounce: bool = false,
	elevated_z: int = 20
) -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	if _scale_tween != null and _scale_tween.is_valid():
		_scale_tween.kill()
	_sync_card_geometry()

	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		_visual_card.position = Vector2.ZERO
		_visual_card.scale = Vector2.ONE
		_visual_card.rotation = 0.0
		_visual_card.z_index = 0
		return

	var delta := from_global - _host.global_position
	var dist := delta.length()
	if dist < 1.0 and from_scale.is_equal_approx(Vector2.ONE) and absf(from_rotation) < 0.005:
		_visual_card.position = Vector2.ZERO
		_visual_card.scale = Vector2.ONE
		_visual_card.rotation = 0.0
		_visual_card.z_index = 0
		return

	_visual_card.position = delta
	_visual_card.scale = from_scale
	_visual_card.rotation = from_rotation
	_visual_card.pivot_offset = _visual_card.size * 0.5
	_visual_card.z_index = elevated_z

	var dur := clampf(0.16 + dist / 4200.0, 0.16, 0.24) if not settle_bounce else clampf(0.15 + dist / 4800.0, 0.15, 0.22)
	_move_tween = create_tween()
	if delay > 0.0:
		_move_tween.tween_interval(delay)
	_move_tween.set_parallel(true)

	if settle_bounce:
		_move_tween.tween_property(_visual_card, "position", Vector2.ZERO, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_move_tween.tween_property(_visual_card, "scale", Vector2.ONE, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_move_tween.tween_property(_visual_card, "rotation", 0.0, dur * 0.85).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_move_tween.tween_property(_visual_card, "position", Vector2.ZERO, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_move_tween.tween_property(_visual_card, "rotation", 0.0, dur * 0.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if dist > 110.0 and from_scale.is_equal_approx(Vector2.ONE):
			var lift := create_tween()
			if delay > 0.0:
				lift.tween_interval(delay)
			lift.tween_property(_visual_card, "scale", Vector2(1.035, 1.035), dur * 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			lift.tween_property(_visual_card, "scale", Vector2.ONE, dur * 0.62).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
			_scale_tween = lift
		else:
			_move_tween.tween_property(_visual_card, "scale", Vector2.ONE, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	_move_tween.set_parallel(false)
	_move_tween.tween_callback(func() -> void:
		_visual_card.position = Vector2.ZERO
		_visual_card.scale = Vector2.ONE
		_visual_card.rotation = 0.0
		_visual_card.z_index = 0
	)


func cancel_slide_anim() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	if _scale_tween != null and _scale_tween.is_valid():
		_scale_tween.kill()
	_visual_card.position = Vector2.ZERO
	_visual_card.scale = Vector2.ONE
	_visual_card.rotation = 0.0
	_visual_card.z_index = 0


func is_sliding() -> bool:
	return _move_tween != null and _move_tween.is_valid() and _move_tween.is_running()


func play_pop_anim() -> void:
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		return
	if _scale_tween != null and _scale_tween.is_valid():
		_scale_tween.kill()
	_visual_card.pivot_offset = _visual_card.size * 0.5
	_scale_tween = create_tween()
	_scale_tween.tween_property(_visual_card, "scale", Vector2(1.08, 0.93), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_scale_tween.tween_property(_visual_card, "scale", Vector2(0.97, 1.04), 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_scale_tween.tween_property(_visual_card, "scale", Vector2.ONE, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _start_socket_pulse() -> void:
	_stop_socket_pulse()
	if bool(TuningStore.get_value("ui.reduced_motion", false)):
		_socket_preview_icon.modulate = Color(1.0, 1.0, 1.0, 0.30)
		return
	_socket_preview_icon.modulate = Color(1.0, 1.0, 1.0, 0.24)
	_socket_pulse_tween = create_tween().set_loops()
	_socket_pulse_tween.tween_property(_socket_preview_icon, "modulate:a", 0.42, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_socket_pulse_tween.tween_property(_socket_preview_icon, "modulate:a", 0.20, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _stop_socket_pulse() -> void:
	if _socket_pulse_tween != null and _socket_pulse_tween.is_valid():
		_socket_pulse_tween.kill()
	_socket_preview_icon.modulate = Color(1.0, 1.0, 1.0, 0.30)


func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		slot_pointer_down.emit(slot_index, event.global_position)
		if not slot_pointer_down.get_connections().is_empty():
			accept_event()
		else:
			slot_clicked.emit(slot_index)


func _refresh_style() -> void:
	var pad := get_card_pad()
	var radius := get_card_radius()

	_header_margin.add_theme_constant_override("margin_left", pad)
	_header_margin.add_theme_constant_override("margin_right", pad)
	_header_margin.add_theme_constant_override("margin_top", pad)
	_header_margin.add_theme_constant_override("margin_bottom", pad)

	if highlight_mode == "drag_placeholder":
		_visual_card.visible = false
		_socket_panel.visible = true
		_header_margin.z_index = 25
		var socket_bg := Color("fff5d1")
		var socket_border := CandyTheme.COLOR_GOLD_DARK
		if CandyTheme.BEAN_META.has(_placeholder_color_id):
			var pmeta: Dictionary = CandyTheme.BEAN_META[_placeholder_color_id]
			socket_bg = (pmeta.bg as Color).lerp(Color("fff5d1"), 0.55)
			socket_border = pmeta.color as Color
		_socket_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(socket_bg, socket_border, radius, 3, pad, 0))
		_index_label.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
		_tag_label.add_theme_color_override("font_color", CandyTheme.COLOR_CORAL)
		return

	_visual_card.visible = true
	_socket_panel.visible = false
	_header_margin.z_index = 2

	var bg := CandyTheme.COLOR_CREAM
	var border := CandyTheme.COLOR_WARM_BORDER
	var border_w := 2
	var shadow_y := 2

	if highlight_mode == "empty":
		bg = Color(0.95, 0.90, 0.84, 0.55)
		border = Color(0.75, 0.64, 0.53, 0.45)
		shadow_y = 0
		_index_label.add_theme_color_override("font_color", Color(0.55, 0.46, 0.39, 0.55))
		_tag_label.add_theme_color_override("font_color", Color(0.55, 0.46, 0.39, 0.55))
	elif highlight_mode == "mystery":
		bg = CandyTheme.COLOR_LAVENDER_BG
		border = CandyTheme.COLOR_LAVENDER
		border_w = 2
		_index_label.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
		_tag_label.add_theme_color_override("font_color", CandyTheme.COLOR_CORAL)
	elif highlight_mode == "kicked":
		bg = Color("ffd4d1")
		border = Color("e53935")
		border_w = 3
		shadow_y = 0
		_index_label.add_theme_color_override("font_color", Color("b71c1c"))
		_tag_label.add_theme_color_override("font_color", Color("b71c1c"))
	elif highlight_mode == "target":
		bg = Color("fff0a6")
		border = Color("e53935")
		border_w = 4
		shadow_y = 4
		_index_label.add_theme_color_override("font_color", Color("b71c1c"))
		_tag_label.add_theme_color_override("font_color", Color("b71c1c"))
	elif selected or highlight_mode == "selected":
		bg = Color("fff2b2")
		border = CandyTheme.COLOR_INK
		border_w = 4
		shadow_y = 5
		_index_label.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
		_tag_label.add_theme_color_override("font_color", CandyTheme.COLOR_CORAL)
	elif CandyTheme.BEAN_META.has(color_id):
		var meta: Dictionary = CandyTheme.BEAN_META[color_id]
		bg = meta.bg
		border = Color(meta.color, 0.72)
		_index_label.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
		_tag_label.add_theme_color_override("font_color", CandyTheme.COLOR_CORAL)
		if interactive and _hovered and not _suppress_hover:
			bg = bg.lightened(0.06)
			border = CandyTheme.COLOR_INK
			border_w = 3
			shadow_y = 4
	else:
		_index_label.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)
		_tag_label.add_theme_color_override("font_color", CandyTheme.COLOR_CORAL)

	_visual_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(bg, border, radius, border_w, pad, shadow_y))
