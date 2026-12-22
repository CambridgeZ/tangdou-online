extends Control

const OpenSourceLicenses := preload("res://scripts/manus/open_source_licenses.gd")
const GameFonts := preload("res://scripts/manus/game_fonts.gd")
const WebClipboard := preload("res://scripts/manus/web_clipboard.gd")
const ConnectionType := preload("res://scripts/net/connection.gd")
const ProtocolType := preload("res://scripts/net/protocol.gd")
const VoiceBridgeType := preload("res://scripts/net/voice_bridge.gd")
const PrepStageType := preload("res://scripts/game/prep_stage.gd")
const RpsStageType := preload("res://scripts/game/rps_stage.gd")
const BattleStageType := preload("res://scripts/game/battle_stage.gd")
const RevealStageType := preload("res://scripts/game/reveal_stage.gd")

const PHASE_STEPS := [
	["lobby", "1 集合"],
	["prep", "2 秘密布阵"],
	["rps", "3 猜拳先手"],
	["battle", "4 攻击阶段"],
	["finished", "5 终局揭晓"],
]
const LANDSCAPE_SCALE_SIZE := Vector2i(1280, 720)
const PORTRAIT_SCALE_SIZE := Vector2i(540, 960)
const RESUME_TOKEN_TTL_SEC := 1800

var _connection := ConnectionType.new()
var _voice_bridge := VoiceBridgeType.new()
var _room_code := ""
var _player_name := "糖豆玩家"
var _role := "spectator"
var _resume_token := ""
var _phase := "lobby"
var _last_snapshot_seq := -1
var _last_event_seq := -1
var _last_snapshot: Dictionary = {}
var _has_welcome := false
var _playing := false
var _music_started := false
var _status_key := "connecting"
var _ping_elapsed := 0.0
var _title_bob_time := 0.0
var _title_beans: Array[TextureRect] = []
var _settings_controls: Dictionary = {}
var _is_portrait := false
var _layout_initialized := false
var _forced_portrait := -1 # -1=自动按视口宽高比判断, 0=强制横屏, 1=强制竖屏

# 双人语音连麦状态
var _voice_status := "idle" # idle | ringing | active
var _voice_call_id := ""
var _voice_caller := ""
var _voice_callee := ""
var _voice_ring_remaining_ms := 0
var _voice_connected_sec := 0.0
var _voice_last_shown_sec := -1
var _voice_peer_muted := false
var _voice_local_muted := false
var _voice_reconnecting := false
var _voice_reconnect_remaining_ms := 0
var _voice_last_notice_seq := -1
var _resume_ttl_sec := RESUME_TOKEN_TTL_SEC
var _active_takeover_code := ""
var _voice_pending_action := "" # "" | "invite" | "accept"
var _voice_pending_token := ""
var _voice_pending_call_id := ""
var _voice_toast_text := ""
var _voice_toast_remaining := 0.0
var _voice_toast_is_error := false
var _voice_token_counter := 0
var _voice_ring_beep_timer := 0.0
var _voice_ring_pulse := 0.0
var _pending_copy_jobs: Dictionary = {}
var _copy_feedback_tokens: Dictionary = {}
var _last_copied_text := ""
var _clipboard_sync_queued := false

# 主视觉容器
var _menu: Control
var _title_scroll: ScrollContainer
var _title_top_sp: Control
var _title_bottom_sp: Control
var _title_cols: BoxContainer
var _title_left_card: PanelContainer
var _title_left_v: VBoxContainer
var _title_right_card: PanelContainer
var _title_main_label: Label
var _title_sub_label: Label
var _title_bean_parade: HBoxContainer
var _title_bean_holders: Array[Control] = []
var _title_rules_box: PanelContainer
var _title_lan_tip: PanelContainer
var _name_input: LineEdit
var _quick_start_btn: Button
var _room_input: LineEdit
var _join_btn: Button
var _pending_quick_match := false
var _last_join_mode := "direct"
var _room_locked := false
var _recent_match_card: PanelContainer
var _recent_match_label: Label
var _recent_resume_btn: Button
var _recent_dismiss_btn: Button
var _recent_match_room := ""
var _title_hint: Label
var _title_bgm_btn: Button
var _title_mute_btn: Button

var _session_margin: MarginContainer
var _session_root: VBoxContainer
var _hud_outer_box: BoxContainer
var _hud_primary_row: HBoxContainer
var _hud_actions_row: HBoxContainer
var _hud_actions_spacer: Control
var _hud_sp_r: Control
var _status_pill: PanelContainer
var _status_label: Label
var _room_code_label: Label
var _hud_lock_pill: PanelContainer
var _hud_lock_label: Label
var _copy_btn: Button
var _voice_action_btn: Button
var _voice_live_pill: PanelContainer
var _voice_live_label: Label
var _voice_mute_btn: Button
var _voice_hangup_btn: Button
var _hud_bgm_btn: Button
var _hud_mute_btn: Button
var _step_pills: Dictionary = {}

var _voice_overlay: Control
var _voice_card: PanelContainer
var _voice_card_row: BoxContainer
var _voice_card_title: Label
var _voice_card_desc: Label
var _voice_accept_btn: Button
var _voice_reject_btn: Button
var _voice_cancel_btn: Button
var _voice_dismiss_btn: Button

var _alert_banner: PanelContainer
var _alert_label: Label
var _recovery_actions_row: HFlowContainer
var _recovery_wait_btn: Button
var _recovery_win_btn: Button
var _recovery_takeover_btn: Button
var _recovery_copy_code_btn: Button
var _takeover_claim_row: HBoxContainer
var _takeover_input: LineEdit
var _takeover_submit_btn: Button

var _lobby_view: Control
var _lobby_card: PanelContainer
var _lobby_title: Label
var _lobby_seats_row: HBoxContainer
var _lobby_p1_card: PanelContainer
var _lobby_p2_card: PanelContainer
var _lobby_room_row: BoxContainer
var _lobby_room_big: Label
var _lobby_lock_btn: Button
var _lobby_p1_name: Label
var _lobby_p1_state: Label
var _lobby_p2_name: Label
var _lobby_p2_state: Label
var _lobby_ready_btn: Button
var _lobby_tip: Label

var _prep_stage: PrepStage
var _rps_stage: RpsStage
var _battle_stage: BattleStage
var _reveal_stage: RevealStage

var _settings_overlay: ColorRect
var _settings_panel: PanelContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_connection)
	_connection.text_received.connect(_handle_packet)
	_connection.state_changed.connect(_on_connection_state_changed)
	_connection.disconnected.connect(_on_connection_lost)
	add_child(_voice_bridge)
	_voice_bridge.mic_ready.connect(_on_voice_mic_ready)
	_voice_bridge.mic_failed.connect(_on_voice_mic_failed)
	_voice_bridge.signal_generated.connect(_on_voice_signal_generated)
	_voice_bridge.rtc_state_changed.connect(_on_voice_rtc_state_changed)
	_voice_bridge.speaking_changed.connect(_on_voice_speaking_changed)

	GameFonts.load_glyph_pack([
		CandyTheme.get_font(CandyTheme.FONT_REGULAR_PATH),
		CandyTheme.get_font(CandyTheme.FONT_MEDIUM_PATH),
		CandyTheme.get_font(CandyTheme.FONT_BOLD_PATH),
	], _on_glyph_pack_ready)

	_player_name = _load_saved_name()
	_room_code = _resolve_room_code()

	_build_interface()
	_name_input.text = _player_name
	_room_input.text = _room_code
	_load_saved_audio_prefs()

	TuningStore.value_changed.connect(func(_id: String, _requested: Variant, _active: Variant) -> void:
		_sync_settings_controls()
	)
	_sync_settings_controls()
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	WebClipboard.install()
	_update_responsive_layout(true)
	_show_title_menu()


func _process(delta: float) -> void:
	_connection.poll(delta)
	_poll_pending_copy_jobs(delta)

	if _menu != null and _menu.visible and not bool(TuningStore.get_value("ui.reduced_motion", false)):
		_title_bob_time += delta * 3.8
		for i: int in _title_beans.size():
			_title_beans[i].position.y = sin(_title_bob_time + float(i) * 0.65) * 6.0

	if not _playing:
		return

	if _has_welcome and _connection.state == ConnectionType.State.OPEN:
		_ping_elapsed += delta
		if _ping_elapsed >= 4.0:
			_ping_elapsed = 0.0
			_send_json({"type": "ping", "sent_msec": Time.get_ticks_msec()})
		if _connection.idle_seconds > 12.0:
			_set_status("reconnecting", CandyTheme.COLOR_GOLD_DARK)

	if _voice_status == "active":
		_voice_connected_sec += delta
		var sec_int := int(floor(_voice_connected_sec))
		if sec_int != _voice_last_shown_sec:
			_voice_last_shown_sec = sec_int
			_update_voice_live_label()
	elif _voice_status == "ringing" and _voice_callee == _role:
		_voice_ring_beep_timer += delta
		if _voice_ring_beep_timer >= 2.6:
			_voice_ring_beep_timer = 0.0
			AudioDirector.play_cue("ui.confirm")
		if not bool(TuningStore.get_value("ui.reduced_motion", false)) and _voice_card != null and _voice_overlay.visible:
			_voice_ring_pulse += delta * 5.0
			var pulse := 0.5 + 0.5 * sin(_voice_ring_pulse)
			var border_col := CandyTheme.COLOR_CORAL.lerp(CandyTheme.COLOR_GOLD_DARK, pulse * 0.45)
			_voice_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fffaf0"), border_col, 16, 3, 12, 5))
	else:
		_voice_ring_beep_timer = 0.0
		_voice_ring_pulse = 0.0

	if _voice_toast_remaining > 0.0:
		_voice_toast_remaining = maxf(0.0, _voice_toast_remaining - delta)
		if _voice_toast_remaining <= 0.0:
			_voice_toast_text = ""
			_voice_toast_is_error = false
			_sync_voice_ui()


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch:
		AudioDirector.unlock_audio()
		_start_music()
	if event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed and not event.meta_pressed and not event.alt_pressed:
		var focused := get_viewport().gui_get_focus_owner()
		if focused is LineEdit or focused is TextEdit:
			return
		if event.keycode == KEY_M:
			_toggle_master_muted()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_B:
			_toggle_bgm_muted()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_V and _playing and _voice_status == "active":
			_on_voice_mute_pressed()
			get_viewport().set_input_as_handled()


func _start_music() -> void:
	if _music_started:
		return
	_music_started = AudioDirector.play_music("music.gameplay", 0.25)


func _build_interface() -> void:
	# 1. 满屏暖奶油卡通木桌背景
	var bg := TextureRect.new()
	bg.name = "TableBackground"
	bg.texture = CandyTheme.get_tex(CandyTheme.TEX_TABLE_BG)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# 轻微暖色提亮遮罩让文字对比度更清晰
	var veil := ColorRect.new()
	veil.color = Color(1.0, 0.985, 0.955, 0.22)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)

	# 2. 标题大厅界面
	_build_title_menu()

	# 3. 联机对局壳（顶栏 + 阶段舞台）
	_build_session_shell()

	# 4. 语音连麦非阻塞浮动邀请/提示条
	_build_voice_overlay()

	# 5. 声音与展示设置弹窗（不暂停网络轮询）
	_build_settings_modal()


func _build_title_menu() -> void:
	var margin := MarginContainer.new()
	margin.name = "TitleMenu"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)
	_menu = margin

	_title_scroll = ScrollContainer.new()
	_title_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_title_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_title_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(_title_scroll)

	var root_v := VBoxContainer.new()
	root_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_theme_constant_override("separation", 14)
	_title_scroll.add_child(root_v)

	_title_top_sp = Control.new()
	_title_top_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(_title_top_sp)

	_title_cols = BoxContainer.new()
	_title_cols.vertical = false
	_title_cols.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_cols.add_theme_constant_override("separation", 34)
	root_v.add_child(_title_cols)

	# 左栏：卡通主视觉品牌卡 + 5 颗会弹跳的糖豆 + 4 步简明规则
	_title_left_card = PanelContainer.new()
	_title_left_card.custom_minimum_size = Vector2(560.0, 520.0)
	_title_left_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color(1.0, 0.992, 0.968, 0.96), CandyTheme.COLOR_INK, 26, 4, 26, 7))
	_title_cols.add_child(_title_left_card)

	_title_left_v = VBoxContainer.new()
	_title_left_v.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_left_v.add_theme_constant_override("separation", 12)
	_title_left_card.add_child(_title_left_v)

	var badge := PanelContainer.new()
	badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	badge.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("fff0b8"), CandyTheme.COLOR_INK, 16, 5))
	badge.add_child(CandyTheme.make_label("双人实时联机 · 秘密布阵 · 策略攻击", 14, CandyTheme.COLOR_INK, CandyTheme.FONT_CAPTION_PATH))
	_title_left_v.add_child(badge)

	_title_main_label = CandyTheme.make_label(I18n.t("app.title"), 62, CandyTheme.COLOR_INK, CandyTheme.FONT_TITLE_PATH)
	_title_main_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_main_label.add_theme_color_override("font_outline_color", Color("ffc928"))
	_title_main_label.add_theme_constant_override("outline_size", 8)
	_title_left_v.add_child(_title_main_label)

	_title_sub_label = CandyTheme.make_label("五色糖豆 · 暗战踢豆大对决", 21, CandyTheme.COLOR_CORAL, CandyTheme.FONT_TITLE_TRACKED_PATH)
	_title_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_left_v.add_child(_title_sub_label)

	# 5 颗五色卡通糖豆列队展示
	_title_bean_parade = HBoxContainer.new()
	_title_bean_parade.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_bean_parade.custom_minimum_size.y = 92.0
	_title_bean_parade.add_theme_constant_override("separation", 14)
	_title_left_v.add_child(_title_bean_parade)
	for c: String in TangdouProtocol.COLORS:
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(78.0, 82.0)
		var pic := CandyTheme.make_texture_rect(CandyTheme.get_bean_tex(c), Vector2(76.0, 76.0))
		pic.size = Vector2(76.0, 76.0)
		holder.add_child(pic)
		_title_bean_holders.append(holder)
		_title_beans.append(pic)
		_title_bean_parade.add_child(holder)

	# 四步核心玩法彩条卡
	_title_rules_box = PanelContainer.new()
	_title_rules_box.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_WARM_PANEL, CandyTheme.COLOR_WARM_BORDER, 18, 2, 14, 2))
	_title_left_v.add_child(_title_rules_box)

	var rules_v := VBoxContainer.new()
	rules_v.add_theme_constant_override("separation", 7)
	_title_rules_box.add_child(rules_v)
	var rule_lines := [
		["1", "每人拥有 25 颗糖豆（红/绿/蓝/黄/褐各 5 颗），3 分钟内秘密排布顺序。", CandyTheme.COLOR_CORAL],
		["2", "开局通过石头剪刀布决定先手，平局自动重赛直到分出先后。", CandyTheme.COLOR_SKY],
		["3", "双方轮流选择颜色攻击（每步限 60 秒，超时视为放弃），从对方队底数到首颗同色豆连同前方一并踢走补位。", CandyTheme.COLOR_MINT],
		["4", "攻方在胜负前看不到自己的攻击效果，但受击方会立刻看到自己哪些豆子没了；清空对手 25 颗即刻大揭晓！", CandyTheme.COLOR_LAVENDER],
	]
	for item: Array in rule_lines:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var num_pill := PanelContainer.new()
		num_pill.custom_minimum_size = Vector2(28.0, 28.0)
		num_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		num_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(item[2] as Color, CandyTheme.COLOR_INK, 8, 2))
		var num_lbl := CandyTheme.make_label(str(item[0]), 13, Color.WHITE, CandyTheme.FONT_BOLD_PATH)
		num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		num_pill.add_child(num_lbl)
		row.add_child(num_pill)
		var txt := CandyTheme.make_label(str(item[1]), 14, CandyTheme.COLOR_INK, CandyTheme.FONT_MEDIUM_PATH)
		txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(txt)
		rules_v.add_child(row)

	# 右栏：创建/加入房间操作卡
	_title_right_card = PanelContainer.new()
	_title_right_card.custom_minimum_size = Vector2(460.0, 520.0)
	_title_right_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 26, 4, 24, 7))
	_title_cols.add_child(_title_right_card)

	var right_v := VBoxContainer.new()
	right_v.add_theme_constant_override("separation", 12)
	_title_right_card.add_child(right_v)

	var card_head := CandyTheme.make_label("联机房间入口", 24, CandyTheme.COLOR_INK, CandyTheme.FONT_TITLE_PATH)
	card_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_v.add_child(card_head)

	# 昵称输入
	right_v.add_child(CandyTheme.make_label("你的昵称", 14, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH))
	_name_input = LineEdit.new()
	_name_input.name = "NameInput"
	_name_input.placeholder_text = "输入你的昵称（如 甜豆大王）"
	_name_input.max_length = 12
	_name_input.custom_minimum_size.y = 42.0
	_style_line_edit(_name_input, CandyTheme.FONT_MEDIUM_PATH, 18)
	right_v.add_child(_name_input)

	# 主 CTA 1：一键快速开始（自动匹配在线公开空房 / 无人等待自动开新房）
	_quick_start_btn = Button.new()
	_quick_start_btn.name = "QuickStartButton"
	_quick_start_btn.text = I18n.t("play.quick_start")
	_quick_start_btn.tooltip_text = "优先匹配在线等待的公开房，无人等待则自动创建新公开房"
	_quick_start_btn.custom_minimum_size.y = 50.0
	CandyTheme.style_button(_quick_start_btn, CandyTheme.COLOR_MINT, Color.WHITE, 19, 16, 18, 10)
	_quick_start_btn.pressed.connect(_start_quick_match)
	right_v.add_child(_quick_start_btn)

	# 房间码输入 + 随机换号
	var room_head := HBoxContainer.new()
	right_v.add_child(room_head)
	var room_lbl := CandyTheme.make_label("或输入房号与好友同房（进房后可上锁）", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	room_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_head.add_child(room_lbl)

	var room_row := HBoxContainer.new()
	room_row.add_theme_constant_override("separation", 8)
	right_v.add_child(room_row)

	_room_input = LineEdit.new()
	_room_input.name = "RoomInput"
	_room_input.max_length = 128
	_room_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_input.custom_minimum_size.y = 48.0
	_style_line_edit(_room_input, CandyTheme.FONT_CODE_PATH, 24)
	_room_input.text_changed.connect(_on_room_input_changed)
	room_row.add_child(_room_input)

	var random_btn := Button.new()
	random_btn.text = "换一房号"
	random_btn.custom_minimum_size = Vector2(102.0, 48.0)
	CandyTheme.style_button(random_btn, Color("fff3e0"), CandyTheme.COLOR_INK, 14, 14, 10, 8)
	random_btn.pressed.connect(func() -> void:
		AudioDirector.unlock_audio()
		AudioDirector.play_cue("bean.pop")
		_room_code = _generate_room_code()
		_room_input.text = _room_code
	)
	room_row.add_child(random_btn)

	# 主 CTA 2：按指定房号创建 / 加入
	_join_btn = Button.new()
	_join_btn.name = "JoinRoomButton"
	_join_btn.text = I18n.t("play.join")
	_join_btn.custom_minimum_size.y = 46.0
	CandyTheme.style_button(_join_btn, CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 18, 16, 18, 9)
	_join_btn.pressed.connect(_start_game)
	right_v.add_child(_join_btn)

	# 最近未结束的对局快捷恢复卡（按房间号持久化凭证后自动展示）
	_recent_match_card = PanelContainer.new()
	_recent_match_card.name = "RecentMatchCard"
	_recent_match_card.visible = false
	_recent_match_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fff4cc"), CandyTheme.COLOR_GOLD_DARK, 14, 2, 10, 2))
	right_v.add_child(_recent_match_card)
	var recent_row := HBoxContainer.new()
	recent_row.add_theme_constant_override("separation", 8)
	_recent_match_card.add_child(recent_row)
	_recent_match_label = CandyTheme.make_label("", 13, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	_recent_match_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recent_match_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	recent_row.add_child(_recent_match_label)
	_recent_resume_btn = Button.new()
	_recent_resume_btn.name = "RecentResumeButton"
	_recent_resume_btn.text = "继续对局"
	CandyTheme.style_button(_recent_resume_btn, CandyTheme.COLOR_MINT, Color.WHITE, 13, 10, 12, 6)
	_recent_resume_btn.pressed.connect(_on_resume_recent_match)
	recent_row.add_child(_recent_resume_btn)
	_recent_dismiss_btn = Button.new()
	_recent_dismiss_btn.name = "RecentDismissButton"
	_recent_dismiss_btn.text = "忽略"
	CandyTheme.style_button(_recent_dismiss_btn, Color("f6efe6"), CandyTheme.COLOR_MUTED, 12, 10, 10, 6)
	_recent_dismiss_btn.pressed.connect(func() -> void:
		AudioDirector.play_cue("ui.cancel")
		_clear_recent_match()
		_refresh_recent_match_card()
	)
	recent_row.add_child(_recent_dismiss_btn)

	_title_hint = CandyTheme.make_label("公开房支持快速自动匹配；进房上锁后仅可凭房号加入。", 12, CandyTheme.COLOR_MUTED, CandyTheme.FONT_REGULAR_PATH)
	_title_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_v.add_child(_title_hint)

	# 快捷音频设置区（在标题页就可直接调节并同步 TuningStore）
	var sep := ColorRect.new()
	sep.color = CandyTheme.COLOR_WARM_BORDER
	sep.custom_minimum_size.y = 2.0
	right_v.add_child(sep)

	var quick_audio := HBoxContainer.new()
	quick_audio.add_theme_constant_override("separation", 8)
	right_v.add_child(quick_audio)

	_title_bgm_btn = Button.new()
	_title_bgm_btn.name = "TitleBgmButton"
	_title_bgm_btn.tooltip_text = "开关背景音乐 BGM（快捷键 B）"
	_title_bgm_btn.pressed.connect(_toggle_bgm_muted)
	quick_audio.add_child(_title_bgm_btn)

	_title_mute_btn = Button.new()
	_title_mute_btn.name = "TitleMuteButton"
	_title_mute_btn.tooltip_text = "一键静音或恢复全部游戏声音（快捷键 M）"
	_title_mute_btn.pressed.connect(_toggle_master_muted)
	quick_audio.add_child(_title_mute_btn)

	var quick_settings_btn := Button.new()
	quick_settings_btn.text = "更多设置"
	quick_settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CandyTheme.style_button(quick_settings_btn, Color("e8f3ff"), CandyTheme.COLOR_INK, 13, 12, 10, 8)
	quick_settings_btn.pressed.connect(func() -> void:
		AudioDirector.unlock_audio()
		AudioDirector.play_cue("bean.pop")
		_settings_overlay.visible = true
	)
	quick_audio.add_child(quick_settings_btn)

	var license_btn := Button.new()
	license_btn.text = I18n.t("licenses")
	CandyTheme.style_button(license_btn, Color("f6efe6"), CandyTheme.COLOR_MUTED, 13, 12, 10, 8)
	license_btn.pressed.connect(func() -> void: OpenSourceLicenses.open(self))
	quick_audio.add_child(license_btn)

	_title_lan_tip = PanelContainer.new()
	_title_lan_tip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_title_lan_tip.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_WARM_PANEL, CandyTheme.COLOR_WARM_BORDER, 16, 2, 12, 2))
	right_v.add_child(_title_lan_tip)
	var lan_v := VBoxContainer.new()
	lan_v.alignment = BoxContainer.ALIGNMENT_CENTER
	lan_v.add_theme_constant_override("separation", 4)
	_title_lan_tip.add_child(lan_v)
	lan_v.add_child(CandyTheme.make_label("双人开局小贴士", 14, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH))
	var lan_desc := CandyTheme.make_label("1. 快速开始：两人都点「快速开始」可直接匹配同房，无人在线则自动开新房。\n2. 好友私密房：进房后点击「上锁」，即可限制仅凭房号加入，拒绝快速匹配。", 12, CandyTheme.COLOR_MUTED, CandyTheme.FONT_REGULAR_PATH)
	lan_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lan_v.add_child(lan_desc)

	_title_bottom_sp = Control.new()
	_title_bottom_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(_title_bottom_sp)


func _build_session_shell() -> void:
	_session_margin = MarginContainer.new()
	_session_margin.name = "SessionShell"
	_session_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_session_margin.add_theme_constant_override("margin_left", 18)
	_session_margin.add_theme_constant_override("margin_right", 18)
	_session_margin.add_theme_constant_override("margin_top", 12)
	_session_margin.add_theme_constant_override("margin_bottom", 12)
	_session_margin.visible = false
	add_child(_session_margin)

	_session_root = VBoxContainer.new()
	_session_root.add_theme_constant_override("separation", 8)
	_session_margin.add_child(_session_root)

	# 顶部状态与流程导航条
	var top_panel := PanelContainer.new()
	top_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color(1.0, 0.992, 0.968, 0.96), CandyTheme.COLOR_INK, 18, 3, 8, 4))
	_session_root.add_child(top_panel)

	_hud_outer_box = BoxContainer.new()
	_hud_outer_box.vertical = false
	_hud_outer_box.add_theme_constant_override("separation", 7)
	top_panel.add_child(_hud_outer_box)

	_hud_primary_row = HBoxContainer.new()
	_hud_primary_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_primary_row.add_theme_constant_override("separation", 7)
	_hud_outer_box.add_child(_hud_primary_row)

	# 连接状态胶囊
	_status_pill = PanelContainer.new()
	_status_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("fff6cc"), CandyTheme.COLOR_INK, 12, 5))
	_status_label = CandyTheme.make_label("正在连接…", 13, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	_status_pill.add_child(_status_label)
	_hud_primary_row.add_child(_status_pill)

	# 房间码 + 复制房号
	var room_pill := PanelContainer.new()
	room_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("f3ecff"), CandyTheme.COLOR_LAVENDER, 10, 4))
	var room_h := HBoxContainer.new()
	room_h.add_theme_constant_override("separation", 6)
	room_pill.add_child(room_h)
	room_h.add_child(CandyTheme.make_label("房间", 12, Color("5a3b96"), CandyTheme.FONT_BOLD_PATH))
	_room_code_label = CandyTheme.make_label("------", 16, CandyTheme.COLOR_INK, CandyTheme.FONT_CODE_PATH)
	room_h.add_child(_room_code_label)
	_hud_primary_row.add_child(room_pill)

	_hud_lock_pill = PanelContainer.new()
	_hud_lock_pill.name = "HudLockPill"
	_hud_lock_pill.visible = false
	_hud_lock_pill.tooltip_text = "房间已上锁：仅允许输入房间号进入，拒绝快速匹配"
	_hud_lock_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("ffe6e4"), CandyTheme.COLOR_CORAL, 8, 4))
	_hud_lock_label = CandyTheme.make_label("已锁房", 11, Color("b71c1c"), CandyTheme.FONT_BOLD_PATH)
	_hud_lock_pill.add_child(_hud_lock_label)
	_hud_primary_row.add_child(_hud_lock_pill)

	_copy_btn = Button.new()
	_copy_btn.text = "复制房号"
	CandyTheme.style_button(_copy_btn, Color("fff3e0"), CandyTheme.COLOR_INK, 12, 10, 10, 5)
	_copy_btn.button_down.connect(func() -> void: WebClipboard.arm("room", _room_code))
	_copy_btn.item_rect_changed.connect(_queue_clipboard_hotspot_sync)
	_copy_btn.visibility_changed.connect(_queue_clipboard_hotspot_sync)
	_copy_btn.mouse_entered.connect(_queue_clipboard_hotspot_sync)
	_copy_btn.pressed.connect(_copy_room_invite)
	_hud_primary_row.add_child(_copy_btn)

	# 中央 5 步阶段条
	var sp_l := Control.new()
	sp_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_primary_row.add_child(sp_l)

	var steps_row := HBoxContainer.new()
	steps_row.add_theme_constant_override("separation", 6)
	_hud_primary_row.add_child(steps_row)
	for pair: Array in PHASE_STEPS:
		var p_id := str(pair[0])
		var pill := PanelContainer.new()
		pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("f4ece2"), CandyTheme.COLOR_WARM_BORDER, 9, 4))
		var lbl := CandyTheme.make_label(str(pair[1]), 12, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
		pill.add_child(lbl)
		_step_pills[p_id] = {"pill": pill, "label": lbl}
		steps_row.add_child(pill)

	_hud_sp_r = Control.new()
	_hud_sp_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_primary_row.add_child(_hud_sp_r)

	_hud_actions_row = HBoxContainer.new()
	_hud_actions_row.add_theme_constant_override("separation", 7)
	_hud_outer_box.add_child(_hud_actions_row)

	# 双人语音连麦常驻快捷控制区
	_voice_action_btn = Button.new()
	_voice_action_btn.name = "HudVoiceActionButton"
	_voice_action_btn.text = I18n.t("voice.call")
	_voice_action_btn.tooltip_text = "发起双人语音连麦，边连麦边玩"
	_voice_action_btn.visible = false
	CandyTheme.style_button(_voice_action_btn, Color("e5f7ff"), CandyTheme.COLOR_INK, 12, 10, 10, 5)
	_voice_action_btn.pressed.connect(_on_voice_action_pressed)
	_hud_actions_row.add_child(_voice_action_btn)

	_voice_live_pill = PanelContainer.new()
	_voice_live_pill.name = "HudVoiceLivePill"
	_voice_live_pill.visible = false
	_voice_live_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("dffbe8"), CandyTheme.COLOR_MINT, 10, 4))
	_voice_live_label = CandyTheme.make_label("连麦 00:00", 12, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	_voice_live_pill.add_child(_voice_live_label)
	_hud_actions_row.add_child(_voice_live_pill)

	_voice_mute_btn = Button.new()
	_voice_mute_btn.name = "HudVoiceMuteButton"
	_voice_mute_btn.text = I18n.t("voice.mic_on")
	_voice_mute_btn.tooltip_text = "开关自己的麦克风（快捷键 V）"
	_voice_mute_btn.visible = false
	CandyTheme.style_button(_voice_mute_btn, Color("e6fbf1"), CandyTheme.COLOR_INK, 12, 10, 9, 5)
	_voice_mute_btn.pressed.connect(_on_voice_mute_pressed)
	_hud_actions_row.add_child(_voice_mute_btn)

	_voice_hangup_btn = Button.new()
	_voice_hangup_btn.name = "HudVoiceHangupButton"
	_voice_hangup_btn.text = I18n.t("voice.hangup")
	_voice_hangup_btn.tooltip_text = "挂断当前语音连麦"
	_voice_hangup_btn.visible = false
	CandyTheme.style_button(_voice_hangup_btn, Color("ffd8d6"), Color("991b1b"), 12, 10, 9, 5)
	_voice_hangup_btn.pressed.connect(_on_voice_hangup_pressed)
	_hud_actions_row.add_child(_voice_hangup_btn)

	_hud_actions_spacer = Control.new()
	_hud_actions_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_actions_spacer.visible = false
	_hud_actions_row.add_child(_hud_actions_spacer)

	# 游玩过程中常驻的 BGM 开关与全静音快捷按钮
	_hud_bgm_btn = Button.new()
	_hud_bgm_btn.name = "HudBgmButton"
	_hud_bgm_btn.tooltip_text = "随时开关背景音乐 BGM，保留音效（快捷键 B）"
	_hud_bgm_btn.pressed.connect(_toggle_bgm_muted)
	_hud_actions_row.add_child(_hud_bgm_btn)

	_hud_mute_btn = Button.new()
	_hud_mute_btn.name = "HudMuteButton"
	_hud_mute_btn.tooltip_text = "一键静音或恢复游戏全部声音（快捷键 M）"
	_hud_mute_btn.pressed.connect(_toggle_master_muted)
	_hud_actions_row.add_child(_hud_mute_btn)

	# 设置 + 退房按钮
	var settings_btn := Button.new()
	settings_btn.text = "设置"
	CandyTheme.style_button(settings_btn, Color("e8f3ff"), CandyTheme.COLOR_INK, 13, 10, 12, 5)
	settings_btn.pressed.connect(func() -> void:
		AudioDirector.unlock_audio()
		AudioDirector.play_cue("bean.pop")
		_settings_overlay.visible = true
	)
	_hud_actions_row.add_child(settings_btn)

	var leave_btn := Button.new()
	leave_btn.text = "退房"
	CandyTheme.style_button(leave_btn, Color("ffe9e9"), CandyTheme.COLOR_INK, 13, 10, 12, 5)
	leave_btn.pressed.connect(_leave_room)
	_hud_actions_row.add_child(leave_btn)

	# 提示横幅（掉线/重连/错误提示）
	_alert_banner = PanelContainer.new()
	_alert_banner.visible = false
	_alert_banner.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("ffe8e6"), CandyTheme.COLOR_CORAL, 14, 2, 8, 2))
	var alert_vbox := VBoxContainer.new()
	alert_vbox.add_theme_constant_override("separation", 6)
	_alert_banner.add_child(alert_vbox)
	_alert_label = CandyTheme.make_label("", 14, Color("991b1b"), CandyTheme.FONT_BOLD_PATH)
	_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	alert_vbox.add_child(_alert_label)

	# 对手掉线恢复操作条（继续等待 / 判胜结束 / 生成一次性接管口令 / 复制口令）
	_recovery_actions_row = HFlowContainer.new()
	_recovery_actions_row.name = "OfflineRecoveryActions"
	_recovery_actions_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_recovery_actions_row.add_theme_constant_override("h_separation", 8)
	_recovery_actions_row.add_theme_constant_override("v_separation", 6)
	_recovery_actions_row.visible = false
	alert_vbox.add_child(_recovery_actions_row)

	_recovery_wait_btn = Button.new()
	_recovery_wait_btn.name = "OfflineKeepWaitingButton"
	_recovery_wait_btn.text = "继续等待"
	CandyTheme.style_button(_recovery_wait_btn, Color("e8f3ff"), CandyTheme.COLOR_INK, 13, 10, 14, 6)
	_recovery_wait_btn.pressed.connect(func() -> void: _send_offline_action("keep_waiting"))
	_recovery_actions_row.add_child(_recovery_wait_btn)

	_recovery_win_btn = Button.new()
	_recovery_win_btn.name = "OfflineClaimWinButton"
	_recovery_win_btn.text = "判胜结束"
	CandyTheme.style_button(_recovery_win_btn, CandyTheme.COLOR_CORAL, Color.WHITE, 13, 10, 14, 6)
	_recovery_win_btn.pressed.connect(func() -> void: _send_offline_action("claim_win"))
	_recovery_actions_row.add_child(_recovery_win_btn)

	_recovery_takeover_btn = Button.new()
	_recovery_takeover_btn.name = "OfflineIssueTakeoverButton"
	_recovery_takeover_btn.text = "生成接管口令"
	CandyTheme.style_button(_recovery_takeover_btn, CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 13, 10, 14, 6)
	_recovery_takeover_btn.pressed.connect(func() -> void: _send_offline_action("issue_takeover"))
	_recovery_actions_row.add_child(_recovery_takeover_btn)

	_recovery_copy_code_btn = Button.new()
	_recovery_copy_code_btn.name = "OfflineCopyTakeoverButton"
	_recovery_copy_code_btn.text = "复制口令"
	_recovery_copy_code_btn.visible = false
	CandyTheme.style_button(_recovery_copy_code_btn, Color("e6fbf1"), CandyTheme.COLOR_INK, 13, 10, 12, 6)
	_recovery_copy_code_btn.button_down.connect(func() -> void: WebClipboard.arm("takeover", _active_takeover_code))
	_recovery_copy_code_btn.item_rect_changed.connect(_queue_clipboard_hotspot_sync)
	_recovery_copy_code_btn.visibility_changed.connect(_queue_clipboard_hotspot_sync)
	_recovery_copy_code_btn.mouse_entered.connect(_queue_clipboard_hotspot_sync)
	_recovery_copy_code_btn.pressed.connect(_copy_takeover_code)
	_recovery_actions_row.add_child(_recovery_copy_code_btn)

	# 换设备重连时（观战态）输入 6 位一次性接管口令恢复原席位
	_takeover_claim_row = HBoxContainer.new()
	_takeover_claim_row.name = "TakeoverClaimRow"
	_takeover_claim_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_takeover_claim_row.add_theme_constant_override("separation", 8)
	_takeover_claim_row.visible = false
	alert_vbox.add_child(_takeover_claim_row)

	_takeover_input = LineEdit.new()
	_takeover_input.name = "TakeoverCodeInput"
	_takeover_input.placeholder_text = "输入6位接管口令恢复原席位"
	_takeover_input.max_length = 6
	_takeover_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_takeover_input.custom_minimum_size = Vector2(220.0, 36.0)
	_style_line_edit(_takeover_input, CandyTheme.FONT_CODE_PATH, 16)
	_takeover_claim_row.add_child(_takeover_input)

	_takeover_submit_btn = Button.new()
	_takeover_submit_btn.name = "TakeoverSubmitButton"
	_takeover_submit_btn.text = "恢复席位"
	CandyTheme.style_button(_takeover_submit_btn, CandyTheme.COLOR_MINT, Color.WHITE, 13, 10, 14, 6)
	_takeover_submit_btn.pressed.connect(_on_submit_takeover_code)
	_takeover_claim_row.add_child(_takeover_submit_btn)

	_session_root.add_child(_alert_banner)

	# 主阶段容器
	var stage_host := Control.new()
	stage_host.name = "StageHost"
	stage_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_session_root.add_child(stage_host)

	# 1) 房间集合大厅
	_lobby_view = _build_lobby_view()
	_lobby_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage_host.add_child(_lobby_view)

	# 2) 3 分钟秘密排兵布阵
	_prep_stage = PrepStageType.new()
	_prep_stage.name = "PrepStage"
	_prep_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prep_stage.visible = false
	_prep_stage.arrangement_updated.connect(_on_arrangement_updated)
	_prep_stage.arrangement_lock_toggled.connect(_on_arrangement_lock_toggled)
	stage_host.add_child(_prep_stage)

	# 3) 石头剪刀布定先手
	_rps_stage = RpsStageType.new()
	_rps_stage.name = "RpsStage"
	_rps_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rps_stage.visible = false
	_rps_stage.rps_picked.connect(_on_rps_picked)
	stage_host.add_child(_rps_stage)

	# 4) 轮流暗选颜色盲攻
	_battle_stage = BattleStageType.new()
	_battle_stage.name = "BattleStage"
	_battle_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_battle_stage.visible = false
	_battle_stage.attack_submitted.connect(_on_attack_submitted)
	stage_host.add_child(_battle_stage)

	# 5) 终局全景大揭晓与复盘
	_reveal_stage = RevealStageType.new()
	_reveal_stage.name = "RevealStage"
	_reveal_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reveal_stage.visible = false
	_reveal_stage.rematch_toggled.connect(_on_rematch_toggled)
	_reveal_stage.leave_requested.connect(_leave_room)
	stage_host.add_child(_reveal_stage)


func _build_lobby_view() -> Control:
	var center := CenterContainer.new()
	center.name = "LobbyView"

	_lobby_card = PanelContainer.new()
	_lobby_card.custom_minimum_size = Vector2(780.0, 470.0)
	_lobby_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 24, 4, 24, 7))
	center.add_child(_lobby_card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 16)
	_lobby_card.add_child(vbox)

	_lobby_title = CandyTheme.make_label("双人糖豆房间 · 等待集合开赛", 30, CandyTheme.COLOR_INK, CandyTheme.FONT_TITLE_PATH)
	_lobby_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_lobby_title)

	_lobby_room_row = BoxContainer.new()
	_lobby_room_row.vertical = false
	_lobby_room_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby_room_row.add_theme_constant_override("separation", 12)
	vbox.add_child(_lobby_room_row)

	var code_inline := HBoxContainer.new()
	code_inline.alignment = BoxContainer.ALIGNMENT_CENTER
	code_inline.add_theme_constant_override("separation", 8)
	_lobby_room_row.add_child(code_inline)
	code_inline.add_child(CandyTheme.make_label("当前房间号：", 16, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH))
	_lobby_room_big = CandyTheme.make_label("------", 30, CandyTheme.COLOR_CORAL, CandyTheme.FONT_CODE_PATH)
	code_inline.add_child(_lobby_room_big)

	_lobby_lock_btn = Button.new()
	_lobby_lock_btn.name = "LobbyLockButton"
	_lobby_lock_btn.text = I18n.t("lobby.room_public")
	_lobby_lock_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_lobby_lock_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lobby_lock_btn.tooltip_text = "当前为公开房间，允许快速开始玩家匹配进入；点击上锁后仅可凭房号加入"
	CandyTheme.style_button(_lobby_lock_btn, Color("e8f5ff"), CandyTheme.COLOR_INK, 14, 12, 14, 7)
	_lobby_lock_btn.pressed.connect(_on_lobby_lock_toggled)
	_lobby_room_row.add_child(_lobby_lock_btn)

	_lobby_seats_row = HBoxContainer.new()
	_lobby_seats_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby_seats_row.add_theme_constant_override("separation", 24)
	vbox.add_child(_lobby_seats_row)

	var p1_card := _make_seat_card("玩家 1 座位", CandyTheme.TEX_BEAN_RED, Color("ffeae9"))
	_lobby_p1_card = p1_card.card
	_lobby_p1_name = p1_card.name
	_lobby_p1_state = p1_card.state
	_lobby_seats_row.add_child(_lobby_p1_card)

	var vs_lbl := CandyTheme.make_label("VS", 28, CandyTheme.COLOR_GOLD_DARK, CandyTheme.FONT_SCORE_PATH)
	_lobby_seats_row.add_child(vs_lbl)

	var p2_card := _make_seat_card("玩家 2 座位", CandyTheme.TEX_BEAN_BLUE, Color("e6f3ff"))
	_lobby_p2_card = p2_card.card
	_lobby_p2_name = p2_card.name
	_lobby_p2_state = p2_card.state
	_lobby_seats_row.add_child(_lobby_p2_card)

	_lobby_ready_btn = Button.new()
	_lobby_ready_btn.name = "LobbyReadyButton"
	_lobby_ready_btn.text = "准备开始布阵"
	_lobby_ready_btn.custom_minimum_size = Vector2(280.0, 56.0)
	_lobby_ready_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	CandyTheme.style_button(_lobby_ready_btn, CandyTheme.COLOR_MINT, Color.WHITE, 20, 16, 26, 12)
	_lobby_ready_btn.pressed.connect(_on_lobby_ready_pressed)
	vbox.add_child(_lobby_ready_btn)

	_lobby_tip = CandyTheme.make_label("把房间号发给好友（或在本机再开一个浏览器标签页输入同一房间号），双方点击准备即可进入 3 分钟秘密布阵！", 14, CandyTheme.COLOR_MUTED, CandyTheme.FONT_MEDIUM_PATH)
	_lobby_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_lobby_tip)

	return center


func _make_seat_card(role_caption: String, bean_path: String, bg: Color) -> Dictionary:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(280.0, 178.0)
	card.add_theme_stylebox_override("panel", CandyTheme.make_panel(bg, CandyTheme.COLOR_INK, 20, 3, 14, 5))
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	var cap := CandyTheme.make_label(role_caption, 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_BOLD_PATH)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(cap)
	var pic := CandyTheme.make_texture_rect(CandyTheme.get_tex(bean_path), Vector2(64.0, 64.0))
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(pic)
	var name_lbl := CandyTheme.make_label("等待入座…", 18, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(name_lbl)
	var state_lbl := CandyTheme.make_label("空位", 14, CandyTheme.COLOR_MUTED, CandyTheme.FONT_MEDIUM_PATH)
	state_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(state_lbl)
	return {"card": card, "name": name_lbl, "state": state_lbl}


func _build_voice_overlay() -> void:
	_voice_overlay = Control.new()
	_voice_overlay.name = "VoiceOverlay"
	_voice_overlay.anchor_left = 0.0
	_voice_overlay.anchor_right = 1.0
	_voice_overlay.anchor_top = 0.0
	_voice_overlay.anchor_bottom = 0.0
	_voice_overlay.offset_top = 66.0
	_voice_overlay.offset_bottom = 162.0
	_voice_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_voice_overlay.z_index = 70
	_voice_overlay.visible = false
	add_child(_voice_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_voice_overlay.add_child(center)

	_voice_card = PanelContainer.new()
	_voice_card.name = "VoiceInviteCard"
	_voice_card.custom_minimum_size = Vector2(590.0, 0.0)
	_voice_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_voice_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 16, 3, 12, 5))
	center.add_child(_voice_card)

	_voice_card_row = BoxContainer.new()
	_voice_card_row.vertical = false
	_voice_card_row.add_theme_constant_override("separation", 14)
	_voice_card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_voice_card.add_child(_voice_card_row)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 3)
	_voice_card_row.add_child(text_col)

	_voice_card_title = CandyTheme.make_label("", 16, CandyTheme.COLOR_INK, CandyTheme.FONT_BOLD_PATH)
	_voice_card_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(_voice_card_title)

	_voice_card_desc = CandyTheme.make_label("", 13, CandyTheme.COLOR_MUTED, CandyTheme.FONT_MEDIUM_PATH)
	_voice_card_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(_voice_card_desc)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_voice_card_row.add_child(btn_row)

	_voice_accept_btn = Button.new()
	_voice_accept_btn.name = "VoiceAcceptButton"
	_voice_accept_btn.text = I18n.t("voice.accept")
	CandyTheme.style_button(_voice_accept_btn, CandyTheme.COLOR_MINT, Color.WHITE, 14, 12, 16, 8)
	_voice_accept_btn.pressed.connect(_on_voice_accept_pressed)
	btn_row.add_child(_voice_accept_btn)

	_voice_reject_btn = Button.new()
	_voice_reject_btn.name = "VoiceRejectButton"
	_voice_reject_btn.text = I18n.t("voice.reject")
	CandyTheme.style_button(_voice_reject_btn, Color("ffd8d6"), Color("991b1b"), 14, 12, 14, 8)
	_voice_reject_btn.pressed.connect(_on_voice_reject_pressed)
	btn_row.add_child(_voice_reject_btn)

	_voice_cancel_btn = Button.new()
	_voice_cancel_btn.name = "VoiceCancelButton"
	_voice_cancel_btn.text = I18n.t("voice.cancel")
	CandyTheme.style_button(_voice_cancel_btn, CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 14, 12, 14, 8)
	_voice_cancel_btn.pressed.connect(_on_voice_cancel_pressed)
	btn_row.add_child(_voice_cancel_btn)

	_voice_dismiss_btn = Button.new()
	_voice_dismiss_btn.name = "VoiceDismissButton"
	_voice_dismiss_btn.text = "知道了"
	CandyTheme.style_button(_voice_dismiss_btn, Color("f4ece2"), CandyTheme.COLOR_INK, 13, 10, 12, 6)
	_voice_dismiss_btn.pressed.connect(func() -> void:
		_voice_toast_text = ""
		_voice_toast_remaining = 0.0
		_voice_toast_is_error = false
		_sync_voice_ui()
	)
	btn_row.add_child(_voice_dismiss_btn)


func _build_settings_modal() -> void:
	_settings_overlay = ColorRect.new()
	_settings_overlay.name = "SettingsOverlay"
	_settings_overlay.color = Color(0.18, 0.11, 0.06, 0.48)
	_settings_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.z_index = 80
	_settings_overlay.visible = false
	_settings_overlay.visibility_changed.connect(_queue_clipboard_hotspot_sync)
	add_child(_settings_overlay)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings_overlay.add_child(center)

	_settings_panel = PanelContainer.new()
	_settings_panel.custom_minimum_size = Vector2(460.0, 485.0)
	_settings_panel.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 22, 4, 22, 8))
	center.add_child(_settings_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_settings_panel.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title := CandyTheme.make_label("声音与动画设置", 24, CandyTheme.COLOR_INK, CandyTheme.FONT_TITLE_PATH)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "关闭"
	CandyTheme.style_button(close_btn, Color("ffe9e9"), CandyTheme.COLOR_INK, 14, 12, 14, 6)
	close_btn.pressed.connect(func() -> void: _settings_overlay.visible = false)
	header.add_child(close_btn)

	# 全部静音开关
	var mute := CheckButton.new()
	mute.text = I18n.t("mute")
	mute.add_theme_font_override("font", CandyTheme.get_font(CandyTheme.FONT_BOLD_PATH))
	mute.add_theme_font_size_override("font_size", 15)
	mute.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
	mute.toggled.connect(func(v: bool) -> void:
		TuningStore.set_value("audio.master.muted", v, false)
		SaveStore.set_value("audio.master.muted", v)
	)
	vbox.add_child(mute)
	_settings_controls["audio.master.muted"] = mute

	# 单独关闭 BGM 开关
	var music_mute := CheckButton.new()
	music_mute.text = I18n.t("music_mute")
	music_mute.add_theme_font_override("font", CandyTheme.get_font(CandyTheme.FONT_BOLD_PATH))
	music_mute.add_theme_font_size_override("font_size", 15)
	music_mute.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
	music_mute.toggled.connect(func(v: bool) -> void:
		TuningStore.set_value("audio.music.muted", v, false)
		SaveStore.set_value("audio.music.muted", v)
	)
	vbox.add_child(music_mute)
	_settings_controls["audio.music.muted"] = music_mute

	# 滑块项
	var sliders := [
		["audio.music.volume_db", "背景音乐音量", -40.0, 0.0, 1.0],
		["audio.sfx.volume_db", "游戏音效音量", -40.0, 0.0, 1.0],
		["audio.ui.volume_db", "界面提示音量", -40.0, 0.0, 1.0],
		["presentation.replay_speed", "终局复盘播放速度", 0.5, 2.5, 0.25],
	]
	for item: Array in sliders:
		var id := str(item[0])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var lbl := CandyTheme.make_label(str(item[1]), 14, CandyTheme.COLOR_INK, CandyTheme.FONT_MEDIUM_PATH)
		lbl.custom_minimum_size.x = 148.0
		row.add_child(lbl)
		var slider := HSlider.new()
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.min_value = float(item[2])
		slider.max_value = float(item[3])
		slider.step = float(item[4])
		slider.value_changed.connect(func(v: float) -> void: TuningStore.set_value(id, v, false))
		row.add_child(slider)
		vbox.add_child(row)
		_settings_controls[id] = slider

	# 减少动态效果开关
	var reduced := CheckButton.new()
	reduced.text = I18n.t("reduced_motion")
	reduced.add_theme_font_override("font", CandyTheme.get_font(CandyTheme.FONT_BOLD_PATH))
	reduced.add_theme_font_size_override("font_size", 15)
	reduced.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
	reduced.toggled.connect(func(v: bool) -> void: TuningStore.set_value("ui.reduced_motion", v, false))
	vbox.add_child(reduced)
	_settings_controls["ui.reduced_motion"] = reduced


func _sync_settings_controls() -> void:
	for id: String in _settings_controls:
		var ctrl: Control = _settings_controls[id]
		if ctrl is CheckButton:
			(ctrl as CheckButton).set_pressed_no_signal(bool(TuningStore.get_value(id, false)))
		elif ctrl is HSlider:
			(ctrl as HSlider).set_value_no_signal(float(TuningStore.get_value(id, 0.0)))
	_sync_quick_audio_buttons()


func _load_saved_audio_prefs() -> void:
	var saved_master: Variant = SaveStore.get_value("audio.master.muted", null)
	if saved_master is bool:
		TuningStore.set_value("audio.master.muted", bool(saved_master), false)
	var saved_music: Variant = SaveStore.get_value("audio.music.muted", null)
	if saved_music is bool:
		TuningStore.set_value("audio.music.muted", bool(saved_music), false)


func _toggle_bgm_muted() -> void:
	AudioDirector.unlock_audio()
	var master_muted := bool(TuningStore.get_value("audio.master.muted", false))
	var music_muted := bool(TuningStore.get_value("audio.music.muted", false))
	if master_muted:
		# 如果当前处于全局静音，玩家点击 BGM 按钮时顺手解除全局静音并开启 BGM，确保立刻听到音乐
		TuningStore.set_values({"audio.master.muted": false, "audio.music.muted": false}, false)
		SaveStore.set_value("audio.master.muted", false)
		SaveStore.set_value("audio.music.muted", false)
		_start_music()
		AudioDirector.play_cue("bean.pop")
		return
	var next_muted := not music_muted
	TuningStore.set_value("audio.music.muted", next_muted, false)
	SaveStore.set_value("audio.music.muted", next_muted)
	if not next_muted:
		_start_music()
		AudioDirector.play_cue("bean.pop")
	else:
		AudioDirector.play_cue("ui.cancel")


func _toggle_master_muted() -> void:
	AudioDirector.unlock_audio()
	var next_muted := not bool(TuningStore.get_value("audio.master.muted", false))
	TuningStore.set_value("audio.master.muted", next_muted, false)
	SaveStore.set_value("audio.master.muted", next_muted)
	if not next_muted:
		_start_music()
		AudioDirector.play_cue("bean.pop")


func _sync_quick_audio_buttons() -> void:
	var master_muted := bool(TuningStore.get_value("audio.master.muted", false))
	var music_muted := bool(TuningStore.get_value("audio.music.muted", false))
	var bgm_active := (not master_muted) and (not music_muted)
	var bgm_text := I18n.t("bgm.on") if bgm_active else I18n.t("bgm.off")
	var bgm_bg := Color("e6fbf1") if bgm_active else Color("efe7df")
	var bgm_fg := CandyTheme.COLOR_INK if bgm_active else CandyTheme.COLOR_MUTED
	var mute_text := I18n.t("sound.muted") if master_muted else I18n.t("sound.on")
	var mute_bg := Color("ffd8d6") if master_muted else Color("e8f3ff")
	var mute_fg := Color("991b1b") if master_muted else CandyTheme.COLOR_INK

	if _hud_bgm_btn != null:
		_hud_bgm_btn.text = bgm_text
		CandyTheme.style_button(_hud_bgm_btn, bgm_bg, bgm_fg, 12, 10, 10, 5)
	if _hud_mute_btn != null:
		_hud_mute_btn.text = mute_text
		CandyTheme.style_button(_hud_mute_btn, mute_bg, mute_fg, 12, 10, 10, 5)
	if _title_bgm_btn != null:
		_title_bgm_btn.text = bgm_text
		CandyTheme.style_button(_title_bgm_btn, bgm_bg, bgm_fg, 13, 12, 10, 8)
	if _title_mute_btn != null:
		_title_mute_btn.text = mute_text
		CandyTheme.style_button(_title_mute_btn, mute_bg, mute_fg, 13, 12, 10, 8)


func _style_line_edit(edit: LineEdit, font_path: String, font_size: int) -> void:
	edit.add_theme_font_override("font", CandyTheme.get_font(font_path))
	edit.add_theme_font_size_override("font_size", font_size)
	edit.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
	edit.add_theme_color_override("font_placeholder_color", Color(CandyTheme.COLOR_MUTED, 0.6))
	edit.add_theme_color_override("caret_color", CandyTheme.COLOR_CORAL)
	edit.add_theme_stylebox_override("normal", CandyTheme.make_panel(Color("fff8ee"), CandyTheme.COLOR_INK, 14, 3, 10, 2))
	edit.add_theme_stylebox_override("focus", CandyTheme.make_panel(Color.WHITE, CandyTheme.COLOR_SKY, 14, 4, 10, 3))


func _show_title_menu() -> void:
	_menu.visible = true
	_session_root.get_parent().visible = false
	_hide_alert()
	_settings_overlay.visible = false
	if _voice_overlay != null:
		_voice_overlay.visible = false
	_refresh_recent_match_card()
	WebClipboard.hide_fallback_bar()
	_queue_clipboard_hotspot_sync()


func _show_session_shell() -> void:
	_menu.visible = false
	_session_root.get_parent().visible = true
	_room_code_label.text = _room_code
	_lobby_room_big.text = _room_code
	_queue_clipboard_hotspot_sync()


func _start_game() -> void:
	AudioDirector.unlock_audio()
	_start_music()
	var typed_room := _sanitize_room(_room_input.text)
	if typed_room.length() < 4:
		typed_room = _generate_room_code()
	_room_code = typed_room
	_room_input.text = _room_code

	var raw_name := _name_input.text.strip_edges()
	_player_name = CandyTheme.clean_name(raw_name, "糖豆玩家")
	_name_input.text = _player_name
	_save_player_name(_player_name)

	if OS.has_feature("web"):
		_write_room_url(_room_code)

	AudioDirector.play_cue("ui.confirm")
	_pending_quick_match = false
	_last_join_mode = "direct"
	_room_locked = false
	_sync_room_lock_ui()
	_playing = true
	_has_welcome = false
	_last_snapshot_seq = -1
	_last_event_seq = -1
	_last_snapshot = {}
	_reset_voice_session()
	_show_session_shell()
	_switch_stage("lobby")
	_set_status("connecting", CandyTheme.COLOR_GOLD_DARK)
	_connection.start(ProtocolType.BUILD, "TANGDOU_WS_URL", _websocket_url)


func _start_quick_match() -> void:
	AudioDirector.unlock_audio()
	_start_music()
	var raw_name := _name_input.text.strip_edges()
	_player_name = CandyTheme.clean_name(raw_name, "糖豆玩家")
	_name_input.text = _player_name
	_save_player_name(_player_name)

	AudioDirector.play_cue("ui.confirm")
	_pending_quick_match = true
	_last_join_mode = "quick"
	_room_locked = false
	_room_code = ""
	_resume_token = ""
	_playing = true
	_has_welcome = false
	_last_snapshot_seq = -1
	_last_event_seq = -1
	_last_snapshot = {}
	_reset_voice_session()
	_show_session_shell()
	_room_code_label.text = "匹配中"
	_lobby_room_big.text = "匹配中…"
	_lobby_tip.text = I18n.t("lobby.quick_matching")
	_sync_room_lock_ui()
	_switch_stage("lobby")
	_set_status("connecting", CandyTheme.COLOR_GOLD_DARK)
	_connection.start(ProtocolType.BUILD, "TANGDOU_WS_URL", _websocket_url)


func _leave_room() -> void:
	AudioDirector.play_cue("ui.cancel")
	if _phase in ["lobby", "finished"]:
		_clear_recent_match()
	_playing = false
	_pending_quick_match = false
	_last_join_mode = "direct"
	_room_locked = false
	_sync_room_lock_ui()
	_has_welcome = false
	_last_snapshot_seq = -1
	_last_event_seq = -1
	_last_snapshot = {}
	_active_takeover_code = ""
	if _room_code.length() < 4:
		_room_code = _generate_room_code()
		_room_input.text = _room_code
	_reset_voice_session()
	_connection.stop()
	_show_title_menu()


func _websocket_url(endpoint: String) -> String:
	if _pending_quick_match:
		return endpoint + "?mode=quick&name=" + _player_name.uri_encode()
	_resume_token = _load_resume_token(_room_code, endpoint)
	var url := endpoint + "?room=" + _room_code.uri_encode() + "&name=" + _player_name.uri_encode()
	if not _resume_token.is_empty():
		url += "&resume=" + _resume_token.uri_encode()
	return url


func _on_connection_state_changed() -> void:
	if _connection.state in [ConnectionType.State.DISCOVERING, ConnectionType.State.CONNECTING, ConnectionType.State.OPEN]:
		_has_welcome = false
		_set_status("connecting", CandyTheme.COLOR_GOLD_DARK)
	elif _connection.state == ConnectionType.State.CLOSING:
		_has_welcome = false
		_set_status("reconnecting", CandyTheme.COLOR_GOLD_DARK)
	elif _connection.state == ConnectionType.State.UNAVAILABLE:
		_set_status("service.missing", CandyTheme.COLOR_CORAL)
		_show_alert("未能连接到本地联机服务器（8788 端口），请确认服务器已启动后重试。")


func _on_connection_lost(code: int, was_open: bool) -> void:
	_has_welcome = false
	_reset_voice_session()
	if code == 4001:
		_playing = false
		_connection.stop()
		_set_status("offline", CandyTheme.COLOR_CORAL)
		_show_alert(I18n.t("status.seat_resumed_elsewhere"))
		return
	if code == 1012:
		_set_status("reconnecting", CandyTheme.COLOR_GOLD_DARK)
		_show_alert(I18n.t("status.server_restarting"))
		return
	if was_open:
		AudioDirector.play_cue("ui.cancel")
	_set_status("reconnecting", CandyTheme.COLOR_CORAL)
	_show_alert("与联机服务器断开连接，正在自动尝试恢复席位…")


func _handle_packet(text: String) -> void:
	var header := ProtocolType.parse_packet(text)
	if _pending_quick_match and header.get("type") == "welcome":
		if header.get("marker") is String and header.marker != ProtocolType.BUILD:
			_reject_protocol("protocol.mismatch")
			return
		var assigned_room := str(header.get("room", ""))
		if ProtocolType.valid_room(assigned_room):
			_room_code = assigned_room
			_room_input.text = _room_code
			_room_code_label.text = _room_code
			_lobby_room_big.text = _room_code
	if header.get("type") in ["welcome", "state"] and header.get("room") == _room_code and header.get("marker") is String and header.marker != ProtocolType.BUILD:
		_reject_protocol("protocol.mismatch")
		return
	var message := ProtocolType.decode(text, _room_code, _last_snapshot_seq)
	if message.is_empty():
		return
	match str(message.get("type", "")):
		"welcome":
			_connection.confirm_activity()
			_pending_quick_match = false
			_role = str(message.get("role", "spectator"))
			_resume_token = str(message.get("resume_token", ""))
			_last_join_mode = str(message.get("join_mode", "direct"))
			_room_locked = bool(message.get("locked", false))
			_room_code_label.text = _room_code
			_lobby_room_big.text = _room_code
			_sync_room_lock_ui()
			if OS.has_feature("web") and ProtocolType.valid_room(_room_code):
				_write_room_url(_room_code)
			_queue_clipboard_hotspot_sync()
			var rules: Variant = message.get("rules", {})
			if rules is Dictionary and int(rules.get("room_idle_ms", 0)) > 0:
				_resume_ttl_sec = maxi(60, int(int(rules.get("room_idle_ms", 0)) / 1000))
			_has_welcome = true
			_last_snapshot_seq = -1
			_last_event_seq = -1
			_store_resume_token()
			_hide_alert()
			AudioDirector.play_cue("ui.confirm")
			_set_status("phase.lobby", CandyTheme.COLOR_MINT)
			if _role in ["p1", "p2"]:
				_send_json({"type": "set_name", "name": _player_name})
		"state":
			if not _has_welcome:
				return
			var seq := int(message.get("seq", -1))
			if seq <= _last_snapshot_seq:
				return
			_connection.confirm_activity()
			_last_snapshot_seq = seq
			_last_snapshot = message
			_apply_authoritative_state(message)
		"pong":
			_connection.confirm_activity()
		"voice_signal":
			if not _has_welcome or _role not in ["p1", "p2"]:
				return
			_connection.confirm_activity()
			var cid := str(message.get("call_id", ""))
			var stype := str(message.get("signal_type", ""))
			var sdp := str(message.get("sdp", ""))
			var cand: Variant = message.get("candidate", null)
			_voice_bridge.handle_signal(cid, stype, sdp, cand)
		"error":
			var code := str(message.get("code", "invalid_message"))
			if code in ["room_mismatch", "invalid_message"]:
				_reject_protocol("service.error")
			elif code == "voice_peer_offline":
				_voice_pending_action = ""
				_voice_pending_token = ""
				_voice_bridge.stop("peer_offline")
				_show_voice_toast("对方尚未入座或暂时离线，无法发起语音连麦。", true, 4.0)
			elif code == "voice_busy":
				_show_voice_toast("当前已有进行中的语音连麦。", false, 3.0)
			elif code == "invalid_takeover_code":
				_show_alert("接管口令无效或已过期，请向对手重新获取 6 位一次性口令。")
				if _takeover_claim_row != null and _role == "spectator":
					_takeover_claim_row.visible = true
			elif code == "grace_not_expired":
				_show_alert("对手席位仍在保留倒计时内，超时后才可选择判胜结束。")
			else:
				_show_alert("服务器提示：" + code)


func _reject_protocol(status_key: String = "protocol.mismatch") -> void:
	_playing = false
	_has_welcome = false
	_reset_voice_session()
	_connection.stop(4002, "protocol rejected")
	_set_status(status_key, CandyTheme.COLOR_CORAL)
	_show_alert(I18n.t(status_key))


func _apply_authoritative_state(snapshot: Dictionary) -> void:
	var phase := str(snapshot.get("phase", "lobby"))
	_phase = phase
	_room_locked = bool(snapshot.get("locked", false))
	_sync_room_lock_ui()
	_switch_stage(phase)
	_sync_recent_match_record(phase)

	var both_connected := bool(snapshot.get("both_connected", false))
	var phase_key := "phase." + phase
	if _role == "spectator":
		_set_status("spectator", CandyTheme.COLOR_SKY)
	else:
		_set_status(phase_key, CandyTheme.COLOR_MINT if both_connected else CandyTheme.COLOR_GOLD_DARK)

	_update_offline_recovery_banner(snapshot, phase, both_connected)

	match phase:
		"lobby":
			_render_lobby(snapshot)
		"prep":
			_prep_stage.apply_state(snapshot, _role)
		"rps":
			_rps_stage.apply_state(snapshot, _role)
		"battle":
			_battle_stage.apply_state(snapshot, _role)
		"finished":
			_reveal_stage.apply_state(snapshot, _role)

	_apply_voice_state(snapshot)
	_handle_server_event(snapshot)


func _render_lobby(snapshot: Dictionary) -> void:
	var players: Dictionary = snapshot.get("players", {})
	var p1: Dictionary = players.get("p1", {})
	var p2: Dictionary = players.get("p2", {})

	var p1_occ := bool(p1.get("occupied", false))
	var p2_occ := bool(p2.get("occupied", false))
	var p1_name := CandyTheme.clean_name(str(p1.get("name", "玩家 1")), "玩家 1")
	var p2_name := CandyTheme.clean_name(str(p2.get("name", "玩家 2")), "玩家 2")

	_lobby_p1_name.text = ("%s%s" % [p1_name, "（你）" if _role == "p1" else ""]) if p1_occ else "等待玩家 1 入座…"
	_lobby_p2_name.text = ("%s%s" % [p2_name, "（你）" if _role == "p2" else ""]) if p2_occ else "等待玩家 2 入座…"

	_lobby_p1_state.text = _seat_state_text(p1)
	_lobby_p2_state.text = _seat_state_text(p2)
	_sync_room_lock_ui()

	if _role == "spectator":
		_lobby_ready_btn.visible = false
		_lobby_tip.text = "当前房间两位选手已满，你正在以观战席位观看本场对局（双方秘密排布同样在终局揭晓）。"
	else:
		_lobby_ready_btn.visible = true
		var my_seat: Dictionary = players.get(_role, {})
		var my_ready := bool(my_seat.get("lobby_ready", false))
		_lobby_ready_btn.text = "取消准备" if my_ready else "准备开始布阵"
		CandyTheme.style_button(_lobby_ready_btn, CandyTheme.COLOR_GOLD if my_ready else CandyTheme.COLOR_MINT, CandyTheme.COLOR_INK if my_ready else Color.WHITE, 20, 16, 26, 12)
		if bool(snapshot.get("both_connected", false)):
			if _last_join_mode == "quick_matched":
				_lobby_tip.text = "已为你快速匹配到在线玩家！双方点击「准备开始布阵」即可开赛！"
			else:
				_lobby_tip.text = "两位玩家均已就位！双方都点击「准备开始布阵」后立即开始 3 分钟秘密排兵布阵。"
		elif _room_locked:
			_lobby_tip.text = "房间已上锁：不再接受「快速开始」自动匹配，仅允许输入房号 %s 加入（点击上方按钮可随时解锁）。" % _room_code
		elif _last_join_mode == "quick_created":
			_lobby_tip.text = "当前暂无等待中的公开房，已为你创建公开房间 %s，等待在线玩家快速匹配或凭房号加入！" % _room_code
		else:
			_lobby_tip.text = "当前为公开房间：其他玩家点击「快速开始」会自动匹配进来，也可把房号 %s 发给好友；点击上方「上锁」可限制仅凭房号进入。" % _room_code


func _seat_state_text(seat: Dictionary) -> String:
	if not bool(seat.get("occupied", false)):
		return "空位"
	if not bool(seat.get("connected", false)):
		return "掉线保留中…"
	return "已准备！" if bool(seat.get("lobby_ready", false)) else "在线 · 未准备"


func _switch_stage(phase: String) -> void:
	_lobby_view.visible = (phase == "lobby")
	_prep_stage.visible = (phase == "prep")
	_rps_stage.visible = (phase == "rps")
	_battle_stage.visible = (phase == "battle")
	_reveal_stage.visible = (phase == "finished")

	for p_id: String in _step_pills:
		var entry: Dictionary = _step_pills[p_id]
		var pill: PanelContainer = entry.pill
		var lbl: Label = entry.label
		pill.visible = (not _is_portrait) or (p_id == phase)
		if p_id == phase:
			pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 10, 4))
			lbl.add_theme_color_override("font_color", CandyTheme.COLOR_INK)
		else:
			pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(Color("f4ece2"), CandyTheme.COLOR_WARM_BORDER, 9, 4))
			lbl.add_theme_color_override("font_color", CandyTheme.COLOR_MUTED)


func _handle_server_event(snapshot: Dictionary) -> void:
	var ev: Variant = snapshot.get("event", {})
	if not ev is Dictionary:
		return
	var seq := int(ev.get("seq", -1))
	if _last_event_seq < 0:
		_last_event_seq = seq
		return
	if seq <= _last_event_seq:
		return
	_last_event_seq = seq
	var kind := str(ev.get("kind", ""))
	if kind == "prep_started":
		AudioDirector.play_cue("ui.confirm")
	elif kind == "rps_started":
		AudioDirector.play_cue("rps.reveal")
	elif kind in ["seat_taken_over", "offline_keep_waiting", "takeover_issued"]:
		AudioDirector.play_cue("ui.confirm")
	elif kind == "seat_grace_expired":
		AudioDirector.play_cue("timer.timeout")
	elif kind in ["room_locked", "room_unlocked"]:
		AudioDirector.play_cue("bean.pop")
	elif kind == "voice_invited":
		var actor := str(ev.get("actor", ""))
		if _role in ["p1", "p2"] and actor != _role:
			AudioDirector.play_cue("ui.confirm")
	elif kind == "voice_accepted":
		if _role in ["p1", "p2"]:
			AudioDirector.play_cue("bean.pop")
	elif kind in ["voice_rejected", "voice_cancelled", "voice_ended", "voice_timeout"]:
		if _role in ["p1", "p2"]:
			AudioDirector.play_cue("ui.cancel")


func _set_status(key: String, color: Color) -> void:
	_status_key = key
	var txt := I18n.t(key)
	if _has_welcome:
		txt += " · " + I18n.t("role." + _role)
	_status_label.text = txt
	_status_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(color.lightened(0.75), color, 12, 5))


func _show_alert(text_msg: String) -> void:
	_alert_label.text = text_msg
	if _recovery_actions_row != null:
		_recovery_actions_row.visible = false
	if _takeover_claim_row != null:
		_takeover_claim_row.visible = false
	_alert_banner.visible = true


func _hide_alert() -> void:
	_alert_banner.visible = false
	_active_takeover_code = ""
	if _recovery_actions_row != null:
		_recovery_actions_row.visible = false
	if _takeover_claim_row != null:
		_takeover_claim_row.visible = false


func _update_offline_recovery_banner(snapshot: Dictionary, phase: String, both_connected: bool) -> void:
	var takeover_avail := bool(snapshot.get("takeover_available", false))
	if _role == "spectator" and takeover_avail and phase in ["prep", "rps", "battle"]:
		_alert_label.text = "有玩家席位已生成一次性接管口令，若你是换设备重连的对手，请输入 6 位口令恢复原席位："
		_recovery_actions_row.visible = false
		_takeover_claim_row.visible = true
		_alert_banner.visible = true
		return
	if both_connected or phase not in ["prep", "rps", "battle"]:
		_hide_alert()
		return
	var rec_raw: Variant = snapshot.get("offline_recovery", null)
	if _role in ["p1", "p2"] and rec_raw is Dictionary and not (rec_raw as Dictionary).is_empty():
		var rec: Dictionary = rec_raw
		var grace_ms := int(rec.get("grace_remaining_ms", 0))
		var grace_expired := bool(rec.get("grace_expired", false))
		var can_claim_win := bool(rec.get("can_claim_win", false))
		var t_code := str(rec.get("takeover_code", ""))
		var t_ms := int(rec.get("takeover_remaining_ms", 0))
		_active_takeover_code = t_code
		var phase_pause_hint := "倒计时已暂停"
		if phase == "prep":
			phase_pause_hint = "布阵倒计时已暂停"
		elif phase == "rps":
			phase_pause_hint = "猜拳倒计时已暂停"
		elif phase == "battle":
			phase_pause_hint = "回合倒计时已暂停"
		var msg := ""
		if grace_expired:
			msg = "对手掉线已超过保留时间，请选择处理方式："
		else:
			msg = "对手暂时掉线，%s（席位保留 %s）…" % [phase_pause_hint, CandyTheme.format_ms(grace_ms)]
		if not t_code.is_empty():
			msg += "\n一次性接管口令：%s（有效期 %s，仅发给换设备重连的对手）" % [t_code, CandyTheme.format_ms(t_ms)]
		_alert_label.text = msg
		_recovery_wait_btn.visible = grace_expired
		_recovery_win_btn.visible = can_claim_win
		_recovery_takeover_btn.visible = true
		_recovery_takeover_btn.text = "刷新接管口令" if not t_code.is_empty() else "生成接管口令"
		_recovery_copy_code_btn.visible = not t_code.is_empty()
		_recovery_actions_row.visible = true
		_takeover_claim_row.visible = false
		_alert_banner.visible = true
		_queue_clipboard_hotspot_sync()
		return
	_show_alert("对手暂时掉线，正在保留对局进度等待对方重连…")


func _send_offline_action(action: String) -> void:
	if not _has_welcome or _role not in ["p1", "p2"]:
		return
	AudioDirector.unlock_audio()
	AudioDirector.play_cue("ui.confirm")
	_send_json({"type": "offline_action", "action": action})


func _copy_takeover_code() -> void:
	if _active_takeover_code.is_empty():
		return
	AudioDirector.play_cue("bean.pop")
	_perform_copy("takeover", _active_takeover_code, "接管口令", _recovery_copy_code_btn)


func _on_submit_takeover_code() -> void:
	if not _has_welcome or _role != "spectator":
		return
	AudioDirector.unlock_audio()
	var code := _sanitize_room(_takeover_input.text)
	_takeover_input.text = code
	if code.length() != 6:
		_show_alert("请输入完整的 6 位一次性接管口令。")
		_takeover_claim_row.visible = true
		return
	AudioDirector.play_cue("ui.confirm")
	_send_json({"type": "claim_takeover", "code": code, "name": _player_name})


# --- 客户端发往权威服务器的消息 ---

func _send_json(payload: Dictionary) -> void:
	if _connection.state != ConnectionType.State.OPEN:
		return
	_connection.send_text(JSON.stringify(payload))


func _on_lobby_ready_pressed() -> void:
	if not _has_welcome or _role == "spectator":
		return
	AudioDirector.unlock_audio()
	var my_seat: Dictionary = _last_snapshot.get("players", {}).get(_role, {})
	var next_ready := not bool(my_seat.get("lobby_ready", false))
	AudioDirector.play_cue("ui.confirm" if next_ready else "ui.cancel")
	_send_json({"type": "set_lobby_ready", "ready": next_ready})


func _on_lobby_lock_toggled() -> void:
	if not _has_welcome or _role not in ["p1", "p2"]:
		return
	AudioDirector.unlock_audio()
	var next_locked := not _room_locked
	AudioDirector.play_cue("ui.confirm" if next_locked else "ui.cancel")
	_send_json({"type": "set_room_lock", "locked": next_locked})


func _sync_room_lock_ui() -> void:
	if _hud_lock_pill != null:
		_hud_lock_pill.visible = _room_locked
	if _lobby_lock_btn == null:
		return
	var can_toggle := _has_welcome and _role in ["p1", "p2"] and not _pending_quick_match
	_lobby_lock_btn.disabled = not can_toggle
	if _room_locked:
		_lobby_lock_btn.text = I18n.t("lobby.room_locked") if can_toggle else I18n.t("lobby.room_locked_ro")
		_lobby_lock_btn.tooltip_text = "房间已上锁：拒绝快速开始自动匹配，仅允许凭房号加入；点击可解锁公开"
		CandyTheme.style_button(_lobby_lock_btn, Color("ffe4e1"), Color("b71c1c"), 13 if _is_portrait else 14, 12, 12 if _is_portrait else 14, 7)
	else:
		_lobby_lock_btn.text = I18n.t("lobby.room_public") if can_toggle else I18n.t("lobby.room_public_ro")
		_lobby_lock_btn.tooltip_text = "当前为公开房间：允许快速开始玩家自动匹配进入；点击上锁后仅可凭房号加入"
		CandyTheme.style_button(_lobby_lock_btn, Color("e8f5ff"), CandyTheme.COLOR_INK, 13 if _is_portrait else 14, 12, 12 if _is_portrait else 14, 7)


func _on_arrangement_updated(queue: Array) -> void:
	if not _has_welcome or _role == "spectator":
		return
	_send_json({"type": "update_arrangement", "queue": queue})


func _on_arrangement_lock_toggled(locked: bool, queue: Array) -> void:
	if not _has_welcome or _role == "spectator":
		return
	if locked:
		_send_json({"type": "lock_arrangement", "queue": queue})
	else:
		_send_json({"type": "unlock_arrangement"})


func _on_rps_picked(choice: String) -> void:
	if not _has_welcome or _role == "spectator":
		return
	_send_json({"type": "rps_pick", "choice": choice})


func _on_attack_submitted(color_id: String) -> void:
	if not _has_welcome or _role == "spectator":
		return
	_send_json({"type": "attack_pick", "color": color_id})


func _on_rematch_toggled(ready: bool) -> void:
	if not _has_welcome or _role == "spectator":
		return
	_send_json({"type": "rematch_ready", "ready": ready})


# --- 双人语音连麦控制与 WebRTC 状态同步 ---

func _reset_voice_session() -> void:
	_voice_status = "idle"
	_voice_call_id = ""
	_voice_caller = ""
	_voice_callee = ""
	_voice_ring_remaining_ms = 0
	_voice_connected_sec = 0.0
	_voice_last_shown_sec = -1
	_voice_peer_muted = false
	_voice_local_muted = false
	_voice_reconnecting = false
	_voice_reconnect_remaining_ms = 0
	_voice_last_notice_seq = -1
	_voice_pending_action = ""
	_voice_pending_token = ""
	_voice_pending_call_id = ""
	_voice_toast_text = ""
	_voice_toast_remaining = 0.0
	_voice_toast_is_error = false
	_voice_ring_beep_timer = 0.0
	_voice_ring_pulse = 0.0
	_voice_bridge.set_tab_call_alert(false, "")
	_voice_bridge.stop("reset")
	_sync_voice_ui()


func _opponent_role() -> String:
	if _role == "p1":
		return "p2"
	if _role == "p2":
		return "p1"
	return ""


func _opponent_display_name() -> String:
	var opp := _opponent_role()
	if opp.is_empty():
		return "对手"
	var players: Variant = _last_snapshot.get("players", {})
	if players is Dictionary:
		var seat: Variant = players.get(opp, {})
		if seat is Dictionary:
			return CandyTheme.clean_name(str(seat.get("name", "对手")), "对手")
	return "对手"


func _next_voice_token() -> String:
	_voice_token_counter += 1
	return "vt_%d_%d" % [Time.get_ticks_msec(), _voice_token_counter]


func _show_voice_toast(message: String, is_error: bool = false, duration: float = 3.8) -> void:
	_voice_toast_text = message
	_voice_toast_is_error = is_error
	_voice_toast_remaining = duration
	_sync_voice_ui()


func _on_voice_action_pressed() -> void:
	if not _has_welcome or _role not in ["p1", "p2"]:
		return
	AudioDirector.unlock_audio()
	if _voice_status == "ringing":
		if _voice_caller == _role:
			_on_voice_cancel_pressed()
		else:
			_sync_voice_ui()
		return
	if _voice_status != "idle":
		return
	if not bool(_last_snapshot.get("both_connected", false)):
		_show_voice_toast(I18n.t("voice.wait_peer"), false, 3.0)
		return
	var preflight_err := _voice_bridge.get_preflight_error()
	if not preflight_err.is_empty():
		_show_voice_toast(preflight_err, true, 6.0)
		return
	AudioDirector.play_cue("bean.pop")
	_voice_pending_action = "invite_mic"
	_voice_pending_call_id = ""
	_voice_pending_token = _next_voice_token()
	# 立即向服务端发出语音连麦邀请，避免等待浏览器麦克风授权弹窗期间对方迟迟收不到提醒
	_send_json({"type": "voice_invite"})
	_voice_bridge.prepare_mic(_voice_pending_token)
	_sync_voice_ui()


func _on_voice_accept_pressed() -> void:
	if not _has_welcome or _role not in ["p1", "p2"]:
		return
	if _voice_status != "ringing" or _voice_callee != _role:
		return
	var preflight_err := _voice_bridge.get_preflight_error()
	if not preflight_err.is_empty():
		_send_json({"type": "voice_reject", "call_id": _voice_call_id})
		_show_voice_toast(preflight_err, true, 6.0)
		return
	AudioDirector.unlock_audio()
	AudioDirector.play_cue("ui.confirm")
	var cid := _voice_call_id
	_voice_pending_action = "accept_mic"
	_voice_pending_call_id = cid
	_voice_pending_token = _next_voice_token()
	_voice_bridge.prepare_mic(_voice_pending_token)
	_send_json({"type": "voice_accept", "call_id": cid})
	_sync_voice_ui()


func _on_voice_reject_pressed() -> void:
	if not _has_welcome or _role not in ["p1", "p2"]:
		return
	if _voice_status != "ringing" or _voice_callee != _role:
		return
	AudioDirector.play_cue("ui.cancel")
	_voice_pending_action = ""
	_voice_pending_token = ""
	_voice_pending_call_id = ""
	_voice_bridge.stop("reject")
	_send_json({"type": "voice_reject", "call_id": _voice_call_id})


func _on_voice_cancel_pressed() -> void:
	if not _has_welcome or _role not in ["p1", "p2"]:
		return
	AudioDirector.play_cue("ui.cancel")
	_voice_pending_action = ""
	_voice_pending_token = ""
	_voice_pending_call_id = ""
	_voice_bridge.stop("cancel")
	if _voice_status == "ringing" and _voice_caller == _role:
		_send_json({"type": "voice_cancel", "call_id": _voice_call_id})
	_sync_voice_ui()


func _on_voice_mute_pressed() -> void:
	if not _has_welcome or _role not in ["p1", "p2"] or _voice_status != "active":
		return
	AudioDirector.unlock_audio()
	var next_muted := not _voice_local_muted
	_voice_local_muted = next_muted
	_voice_bridge.set_muted(next_muted)
	AudioDirector.play_cue("ui.cancel" if next_muted else "bean.pop")
	_send_json({"type": "voice_mute", "muted": next_muted})
	_sync_voice_ui()


func _on_voice_hangup_pressed() -> void:
	if not _has_welcome or _role not in ["p1", "p2"]:
		return
	if _voice_status == "idle":
		return
	AudioDirector.play_cue("ui.cancel")
	var cid := _voice_call_id
	_voice_pending_action = ""
	_voice_pending_token = ""
	_voice_pending_call_id = ""
	_voice_bridge.stop("hangup")
	_send_json({"type": "voice_hangup", "call_id": cid})


func _on_voice_mic_ready(token: String) -> void:
	if token != _voice_pending_token or not _playing or not _has_welcome:
		return
	_voice_pending_action = ""
	_voice_pending_token = ""
	_voice_pending_call_id = ""
	_sync_voice_ui()


func _on_voice_mic_failed(token: String, _code: String, reason: String) -> void:
	if token == _voice_pending_token:
		var pending_cid := _voice_pending_call_id
		_voice_pending_action = ""
		_voice_pending_token = ""
		_voice_pending_call_id = ""
		_voice_bridge.stop("mic_failed")
		if _voice_status == "ringing":
			var cid := _voice_call_id if not _voice_call_id.is_empty() else pending_cid
			if _voice_caller == _role:
				_send_json({"type": "voice_cancel", "call_id": cid})
			elif _voice_callee == _role:
				_send_json({"type": "voice_reject", "call_id": cid})
		elif _voice_status == "active":
			_send_json({"type": "voice_hangup", "call_id": _voice_call_id})
		_show_voice_toast(reason, true, 6.0)
		return
	if _voice_status == "active" and token == _voice_call_id:
		var cid := _voice_call_id
		_voice_bridge.stop("mic_failed")
		_send_json({"type": "voice_hangup", "call_id": cid})
		_show_voice_toast(reason, true, 6.0)


func _on_voice_signal_generated(call_id: String, signal_type: String, sdp: String, candidate: Variant) -> void:
	if not _has_welcome or _voice_status != "active" or call_id != _voice_call_id:
		return
	var payload := {
		"type": "voice_signal",
		"call_id": call_id,
		"signal_type": signal_type,
	}
	if signal_type in ["offer", "answer"]:
		payload["sdp"] = sdp
	else:
		payload["candidate"] = candidate
	_send_json(payload)


func _on_voice_rtc_state_changed(_call_id: String, _rtc_state: String) -> void:
	_sync_voice_ui()


func _on_voice_speaking_changed(_local_speaking: bool, _remote_speaking: bool) -> void:
	if _voice_status == "active":
		_update_voice_live_label()


func _apply_voice_state(snapshot: Dictionary) -> void:
	var voice_raw: Variant = snapshot.get("voice", {})
	if not voice_raw is Dictionary or voice_raw.is_empty():
		_sync_voice_ui()
		return
	var voice: Dictionary = voice_raw
	var prev_status := _voice_status
	var next_status := str(voice.get("status", "idle"))
	var next_call_id := str(voice.get("call_id", ""))
	_voice_status = next_status
	_voice_call_id = next_call_id
	_voice_caller = str(voice.get("caller", ""))
	_voice_callee = str(voice.get("callee", ""))
	_voice_ring_remaining_ms = int(voice.get("ring_remaining_ms", 0))
	_voice_reconnecting = bool(voice.get("reconnecting", false))
	_voice_reconnect_remaining_ms = int(voice.get("reconnect_remaining_ms", 0))

	var muted_map: Variant = voice.get("muted", {})
	if muted_map is Dictionary and _role in ["p1", "p2"]:
		var opp := _opponent_role()
		_voice_peer_muted = bool(muted_map.get(opp, false))
		if next_status == "active":
			_voice_local_muted = bool(muted_map.get(_role, _voice_local_muted))
			_voice_bridge.set_muted(_voice_local_muted)
		else:
			_voice_local_muted = false

	# 处理服务端下发的语音状态变更提示（拒绝/取消/挂断/超时/掉线）
	var notice_raw: Variant = voice.get("notice", {})
	if notice_raw is Dictionary:
		var n_seq := int(notice_raw.get("seq", 0))
		if _voice_last_notice_seq < 0:
			_voice_last_notice_seq = n_seq
		elif n_seq > _voice_last_notice_seq:
			_voice_last_notice_seq = n_seq
			var n_kind := str(notice_raw.get("kind", ""))
			if _role in ["p1", "p2"] and (next_status == "idle" or n_kind == "reconnected"):
				var n_actor := str(notice_raw.get("actor", ""))
				var toast := _format_voice_notice(n_kind, n_actor)
				if not toast.is_empty():
					_show_voice_toast(toast, false, 4.5 if n_kind == "resume_hint" else 3.8)

	# 同步 WebRTC 音轨生命周期
	if _role in ["p1", "p2"] and next_status == "active" and not next_call_id.is_empty():
		if _voice_reconnecting:
			if not _voice_bridge.active_call_id.is_empty():
				_voice_bridge.stop("reconnecting")
		elif _voice_bridge.active_call_id != next_call_id:
			_voice_connected_sec = float(voice.get("connected_ms", 0)) / 1000.0
			_voice_last_shown_sec = int(floor(_voice_connected_sec))
			_voice_pending_action = ""
			_voice_pending_token = ""
			_voice_pending_call_id = ""
			_voice_bridge.start_peer(next_call_id, _voice_caller == _role, _connection.ice_servers)
	else:
			if not _voice_bridge.active_call_id.is_empty() or (prev_status != "idle" and next_status == "idle"):
				_voice_bridge.stop(next_status)
			if next_status == "idle":
				_voice_connected_sec = 0.0
				_voice_last_shown_sec = -1
				if prev_status != "idle" or _voice_pending_action in ["accept", "accept_mic"]:
					_voice_pending_action = ""
					_voice_pending_token = ""
					_voice_pending_call_id = ""

	_sync_voice_ui()


func _format_voice_notice(kind: String, actor: String) -> String:
	var by_me := (actor == _role)
	match kind:
		"rejected":
			return "已拒绝对方的语音连麦邀请" if by_me else I18n.t("voice.notice.rejected")
		"cancelled":
			return "已取消语音连麦邀请" if by_me else I18n.t("voice.notice.cancelled")
		"ended":
			return "已挂断语音连麦" if by_me else "对方已挂断语音连麦"
		"timeout":
			return I18n.t("voice.notice.timeout")
		"peer_offline":
			return I18n.t("voice.notice.peer_offline")
		"reconnected":
			return I18n.t("voice.notice.reconnected")
		"resume_hint":
			return I18n.t("voice.notice.resume_hint")
		_:
			return ""


func _update_voice_live_label() -> void:
	if _voice_live_label == null or _voice_live_pill == null:
		return
	var secs := maxi(0, int(floor(_voice_connected_sec)))
	var clock := "%02d:%02d" % [secs / 60, secs % 60]
	var rtc := _voice_bridge.rtc_state
	var bg := Color("dffbe8")
	var border := CandyTheme.COLOR_MINT
	if _voice_reconnecting:
		var rem_sec := maxi(1, ceili(float(_voice_reconnect_remaining_ms) / 1000.0))
		_voice_live_label.text = "连麦重连中 %ds" % rem_sec
		bg = Color("fff3c4")
		border = CandyTheme.COLOR_GOLD_DARK
	elif _voice_bridge.is_web_voice_runtime() and rtc in ["connecting", "reconnecting"]:
		_voice_live_label.text = I18n.t("voice.connecting")
		bg = Color("fff3c4")
		border = CandyTheme.COLOR_GOLD_DARK
	elif _voice_peer_muted:
		_voice_live_label.text = "对方闭麦 %s" % clock
		bg = Color("f4ece2")
		border = CandyTheme.COLOR_MUTED
	elif _voice_bridge.remote_speaking:
		_voice_live_label.text = "对方说话 %s" % clock
		bg = Color("c5f7d8")
		border = CandyTheme.COLOR_MINT
	else:
		_voice_live_label.text = "连麦 %s" % clock
	_voice_live_pill.add_theme_stylebox_override("panel", CandyTheme.make_pill(bg, border, 10, 4))


func _sync_voice_ui() -> void:
	if _voice_action_btn == null or _voice_overlay == null:
		return
	var is_player := _playing and _has_welcome and (_role in ["p1", "p2"])
	if not is_player:
		_voice_action_btn.visible = false
		_voice_live_pill.visible = false
		_voice_mute_btn.visible = false
		_voice_hangup_btn.visible = false
		_voice_overlay.visible = false
		_voice_bridge.set_tab_call_alert(false, "")
		return

	var both_connected := bool(_last_snapshot.get("both_connected", false))
	var opp_name := _opponent_display_name()
	var incoming_call := (_voice_status == "ringing" and _voice_callee == _role)
	_voice_bridge.set_tab_call_alert(incoming_call, opp_name)

	# 1. 顶栏语音控件
	if _voice_status == "active":
		_voice_action_btn.visible = false
		_voice_live_pill.visible = true
		_voice_mute_btn.visible = true
		_voice_hangup_btn.visible = true
		_update_voice_live_label()
		if _voice_local_muted:
			_voice_mute_btn.text = I18n.t("voice.mic_off")
			CandyTheme.style_button(_voice_mute_btn, Color("ffd8d6"), Color("991b1b"), 12, 10, 9, 5)
		else:
			_voice_mute_btn.text = I18n.t("voice.mic_on")
			CandyTheme.style_button(_voice_mute_btn, Color("e6fbf1"), CandyTheme.COLOR_INK, 12, 10, 9, 5)
	else:
		_voice_action_btn.visible = true
		_voice_live_pill.visible = false
		_voice_mute_btn.visible = false
		_voice_hangup_btn.visible = false
		if _voice_status == "ringing" and _voice_caller == _role:
			_voice_action_btn.disabled = false
			_voice_action_btn.text = I18n.t("voice.calling")
			_voice_action_btn.tooltip_text = "点击可取消语音连麦邀请"
			CandyTheme.style_button(_voice_action_btn, CandyTheme.COLOR_GOLD, CandyTheme.COLOR_INK, 12, 10, 10, 5)
		elif _voice_status == "ringing" and _voice_callee == _role:
			_voice_action_btn.disabled = false
			_voice_action_btn.text = I18n.t("voice.incoming_btn")
			_voice_action_btn.tooltip_text = "%s 邀请你语音连麦，请在下方选择接受或拒绝" % opp_name
			CandyTheme.style_button(_voice_action_btn, CandyTheme.COLOR_CORAL, Color.WHITE, 12, 10, 10, 5)
		else:
			_voice_action_btn.disabled = (not both_connected)
			_voice_action_btn.text = I18n.t("voice.call")
			_voice_action_btn.tooltip_text = "发起双人语音连麦，边连麦边玩" if both_connected else I18n.t("voice.wait_peer")
			CandyTheme.style_button(_voice_action_btn, Color("e5f7ff"), CandyTheme.COLOR_INK, 12, 10, 10, 5)

	# 2. 顶部非阻塞语音邀请 / 呼叫中 / 提示浮窗
	if _voice_status == "ringing" and _voice_callee == _role:
		var sec_left := maxi(1, ceili(float(_voice_ring_remaining_ms) / 1000.0))
		_voice_overlay.visible = true
		_voice_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fffaf0"), CandyTheme.COLOR_CORAL, 16, 3, 12, 5))
		_voice_card_title.text = "%s 邀请你开启语音连麦" % opp_name
		_voice_card_desc.text = "边连麦边玩，随时可闭麦或挂断 · 剩余 %d 秒" % sec_left
		_voice_accept_btn.visible = true
		_voice_accept_btn.disabled = (_voice_pending_action == "accept_mic")
		_voice_accept_btn.text = "开启麦克风…" if _voice_pending_action == "accept_mic" else I18n.t("voice.accept")
		_voice_reject_btn.visible = true
		_voice_cancel_btn.visible = false
		_voice_dismiss_btn.visible = false
	elif _voice_status == "ringing" and _voice_caller == _role:
		var sec_left := maxi(1, ceili(float(_voice_ring_remaining_ms) / 1000.0))
		_voice_overlay.visible = true
		_voice_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color("fffdf5"), CandyTheme.COLOR_GOLD_DARK, 16, 3, 12, 5))
		_voice_card_title.text = "正在邀请 %s 语音连麦…" % opp_name
		_voice_card_desc.text = (
			"请在浏览器弹窗允许麦克风，同时已通知对方 · 剩余 %d 秒" % sec_left
			if _voice_pending_action == "invite_mic"
			else "等待对方接受或拒绝 · 剩余 %d 秒，可继续游玩" % sec_left
		)
		_voice_accept_btn.visible = false
		_voice_reject_btn.visible = false
		_voice_cancel_btn.visible = true
		_voice_dismiss_btn.visible = false
	elif not _voice_toast_text.is_empty():
		_voice_overlay.visible = true
		var border := CandyTheme.COLOR_CORAL if _voice_toast_is_error else CandyTheme.COLOR_SKY
		var bg := Color("fff2f0") if _voice_toast_is_error else Color("f2f8ff")
		_voice_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(bg, border, 16, 2, 12, 4))
		_voice_card_title.text = "语音连麦提示" if not _voice_toast_is_error else "无法开启语音连麦"
		_voice_card_desc.text = _voice_toast_text
		_voice_accept_btn.visible = false
		_voice_reject_btn.visible = false
		_voice_cancel_btn.visible = false
		_voice_dismiss_btn.visible = true
	else:
		_voice_overlay.visible = false


func _copy_room_invite() -> void:
	if _room_code.is_empty():
		return
	AudioDirector.play_cue("bean.pop")
	_perform_copy("room", _room_code, "房间号", _copy_btn)


func _copy_button_default_text(key: String) -> String:
	if key == "room":
		return "复制" if _is_portrait else "复制房号"
	if key == "takeover":
		return "复制口令"
	return "复制"


func _perform_copy(key: String, text: String, title: String, btn: Button) -> void:
	var clean := text.strip_edges()
	if clean.is_empty():
		return
	_last_copied_text = clean
	_pending_copy_jobs.erase(key)
	var res := WebClipboard.copy_or_consume(key, clean)
	var st := str(res.get("status", "fail"))
	var seq := int(res.get("seq", 0))
	if st == "ok":
		WebClipboard.hide_fallback_bar()
		_set_copy_button_feedback(key, btn, "已复制！", 1.6)
	elif st == "pending" and seq > 0:
		if is_instance_valid(btn):
			btn.text = "复制中…"
		_pending_copy_jobs[key] = {
			"seq": seq,
			"elapsed": 0.0,
			"text": clean,
			"title": title,
			"btn": btn,
		}
	else:
		WebClipboard.show_fallback_bar(clean, title)
		_set_copy_button_feedback(key, btn, "上方复制", 2.4)


func _poll_pending_copy_jobs(delta: float) -> void:
	if _pending_copy_jobs.is_empty():
		return
	var done_keys: Array[String] = []
	for key: String in _pending_copy_jobs.keys():
		var job: Dictionary = _pending_copy_jobs[key]
		job["elapsed"] = float(job.get("elapsed", 0.0)) + delta
		var st := WebClipboard.poll_status(int(job.get("seq", 0)))
		if st == "ok":
			WebClipboard.hide_fallback_bar()
			_set_copy_button_feedback(key, job.get("btn") as Button, "已复制！", 1.6)
			done_keys.append(key)
		elif st == "fail" or float(job.get("elapsed", 0.0)) >= 0.55:
			WebClipboard.show_fallback_bar(str(job.get("text", "")), str(job.get("title", "房间号")))
			_set_copy_button_feedback(key, job.get("btn") as Button, "上方复制", 2.4)
			done_keys.append(key)
	for key: String in done_keys:
		_pending_copy_jobs.erase(key)


func _set_copy_button_feedback(key: String, btn: Button, label: String, duration: float) -> void:
	if not is_instance_valid(btn):
		return
	var token := int(_copy_feedback_tokens.get(key, 0)) + 1
	_copy_feedback_tokens[key] = token
	btn.text = label
	var tree := get_tree()
	if tree == null:
		return
	tree.create_timer(duration).timeout.connect(func() -> void:
		if int(_copy_feedback_tokens.get(key, 0)) != token:
			return
		if is_instance_valid(btn):
			btn.text = _copy_button_default_text(key)
	)


func _queue_clipboard_hotspot_sync() -> void:
	if _clipboard_sync_queued:
		return
	_clipboard_sync_queued = true
	call_deferred("_sync_clipboard_hotspots")


func _sync_clipboard_hotspots() -> void:
	_clipboard_sync_queued = false
	var modal_open := _settings_overlay != null and _settings_overlay.visible
	WebClipboard.register_hotspot("room", _copy_btn, _room_code, modal_open)
	WebClipboard.register_hotspot("takeover", _recovery_copy_code_btn, _active_takeover_code, modal_open)


func _on_room_input_changed(new_text: String) -> void:
	var cleaned := _sanitize_room(new_text)
	if cleaned != new_text:
		_room_input.text = cleaned
		_room_input.caret_column = cleaned.length()


func _on_glyph_pack_ready() -> void:
	if not _last_snapshot.is_empty() and _has_welcome:
		_apply_authoritative_state(_last_snapshot)


# --- 桌面横屏 / 手机竖屏自适应布局引擎 ---

func _on_viewport_size_changed() -> void:
	_update_responsive_layout(false)


func _detect_is_portrait() -> bool:
	if _forced_portrait >= 0:
		return _forced_portrait == 1
	var win_size := get_tree().root.size if get_tree() != null and get_tree().root != null else Vector2i.ZERO
	if win_size.x <= 0 or win_size.y <= 0:
		var vr := get_viewport().get_visible_rect().size
		win_size = Vector2i(int(vr.x), int(vr.y))
	if win_size.x <= 0:
		return false
	return float(win_size.y) > float(win_size.x) * 1.02


func _update_responsive_layout(force: bool = false) -> void:
	var want_portrait := _detect_is_portrait()
	if not force and _layout_initialized and want_portrait == _is_portrait:
		return
	_layout_initialized = true
	_is_portrait = want_portrait

	if get_tree() != null and get_tree().root != null:
		var target_scale := PORTRAIT_SCALE_SIZE if _is_portrait else LANDSCAPE_SCALE_SIZE
		if get_tree().root.content_scale_size != target_scale:
			get_tree().root.content_scale_size = target_scale

	_apply_responsive_layout(_is_portrait)


func _apply_responsive_layout(portrait: bool) -> void:
	# 1. 标题页：竖屏采用“紧凑品牌卡 -> 进房操作卡 -> 4步规则卡”单栏可滚动流，首屏即可直接输入房号开局
	var title_margin := _menu as MarginContainer
	if title_margin != null:
		title_margin.add_theme_constant_override("margin_left", 14 if portrait else 42)
		title_margin.add_theme_constant_override("margin_right", 14 if portrait else 42)
		title_margin.add_theme_constant_override("margin_top", 14 if portrait else 28)
		title_margin.add_theme_constant_override("margin_bottom", 14 if portrait else 22)
	_title_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if portrait else ScrollContainer.SCROLL_MODE_DISABLED
	_title_top_sp.visible = not portrait
	_title_bottom_sp.visible = not portrait
	_title_cols.vertical = portrait
	_title_cols.add_theme_constant_override("separation", 12 if portrait else 34)
	_title_left_card.custom_minimum_size = Vector2(0.0, 0.0) if portrait else Vector2(560.0, 520.0)
	_title_left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_title_left_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(Color(1.0, 0.992, 0.968, 0.96), CandyTheme.COLOR_INK, 20 if portrait else 26, 3 if portrait else 4, 14 if portrait else 26, 5 if portrait else 7))
	_title_left_v.add_theme_constant_override("separation", 6 if portrait else 12)
	_title_right_card.custom_minimum_size = Vector2(0.0, 0.0) if portrait else Vector2(460.0, 520.0)
	_title_right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	_title_right_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 20 if portrait else 26, 3 if portrait else 4, 16 if portrait else 24, 5 if portrait else 7))
	_title_main_label.add_theme_font_size_override("font_size", 38 if portrait else 62)
	_title_main_label.add_theme_constant_override("outline_size", 5 if portrait else 8)
	_title_sub_label.add_theme_font_size_override("font_size", 15 if portrait else 21)
	_title_bean_parade.custom_minimum_size.y = 58.0 if portrait else 92.0
	_title_bean_parade.add_theme_constant_override("separation", 8 if portrait else 14)
	var t_holder_sz := Vector2(54.0, 56.0) if portrait else Vector2(78.0, 82.0)
	var t_bean_sz := Vector2(50.0, 50.0) if portrait else Vector2(76.0, 76.0)
	for i: int in _title_bean_holders.size():
		_title_bean_holders[i].custom_minimum_size = t_holder_sz
		_title_beans[i].custom_minimum_size = t_bean_sz
		_title_beans[i].size = t_bean_sz
	_title_lan_tip.visible = not portrait
	if portrait:
		if _title_rules_box.get_parent() != _title_cols:
			_title_rules_box.reparent(_title_cols)
		_title_cols.move_child(_title_rules_box, _title_cols.get_child_count() - 1)
	else:
		if _title_rules_box.get_parent() != _title_left_v:
			_title_rules_box.reparent(_title_left_v)

	# 2. 对局顶栏 HUD：竖屏自动折成紧凑双行，仅保留当前阶段徽章，杜绝横向拥挤裁剪
	_session_margin.add_theme_constant_override("margin_left", 8 if portrait else 18)
	_session_margin.add_theme_constant_override("margin_right", 8 if portrait else 18)
	_session_margin.add_theme_constant_override("margin_top", 6 if portrait else 12)
	_session_margin.add_theme_constant_override("margin_bottom", 6 if portrait else 12)
	_session_root.add_theme_constant_override("separation", 6 if portrait else 8)
	_hud_outer_box.vertical = portrait
	_hud_outer_box.add_theme_constant_override("separation", 6 if portrait else 7)
	_hud_primary_row.add_theme_constant_override("separation", 5 if portrait else 7)
	_hud_actions_row.add_theme_constant_override("separation", 4 if portrait else 7)
	_hud_sp_r.visible = not portrait
	_hud_actions_spacer.visible = portrait
	_copy_btn.text = "复制" if portrait else "复制房号"
	for p_id: String in _step_pills:
		(_step_pills[p_id].pill as PanelContainer).visible = (not portrait) or (p_id == _phase)

	# 3. 集合大厅
	_lobby_card.custom_minimum_size = Vector2(512.0, 0.0) if portrait else Vector2(780.0, 470.0)
	_lobby_card.add_theme_stylebox_override("panel", CandyTheme.make_panel(CandyTheme.COLOR_CREAM, CandyTheme.COLOR_INK, 20 if portrait else 24, 3 if portrait else 4, 16 if portrait else 24, 5 if portrait else 7))
	_lobby_title.add_theme_font_size_override("font_size", 22 if portrait else 30)
	if _lobby_room_row != null:
		_lobby_room_row.vertical = portrait
		_lobby_room_row.add_theme_constant_override("separation", 6 if portrait else 12)
	_sync_room_lock_ui()
	_lobby_seats_row.add_theme_constant_override("separation", 10 if portrait else 24)
	var seat_min := Vector2(204.0, 152.0) if portrait else Vector2(280.0, 178.0)
	_lobby_p1_card.custom_minimum_size = seat_min
	_lobby_p2_card.custom_minimum_size = seat_min

	# 4. 语音悬浮邀请卡与设置弹窗
	_voice_overlay.offset_top = 92.0 if portrait else 66.0
	_voice_overlay.offset_bottom = 220.0 if portrait else 162.0
	_voice_card.custom_minimum_size = Vector2(500.0, 0.0) if portrait else Vector2(590.0, 0.0)
	_voice_card_row.vertical = portrait
	_voice_card_row.add_theme_constant_override("separation", 8 if portrait else 14)
	_settings_panel.custom_minimum_size = Vector2(492.0, 460.0) if portrait else Vector2(460.0, 485.0)

	# 5. 四大核心对局阶段同步切换竖屏 / 横屏布局
	_prep_stage.set_portrait_layout(portrait)
	_rps_stage.set_portrait_layout(portrait)
	_battle_stage.set_portrait_layout(portrait)
	_reveal_stage.set_portrait_layout(portrait)
	_queue_clipboard_hotspot_sync()


# --- 供测试与原生截图注入状态快照的统一入口 ---

func debug_set_portrait_mode(enabled: bool) -> void:
	_forced_portrait = 1 if enabled else 0
	_update_responsive_layout(true)


func debug_reset_responsive_mode() -> void:
	_forced_portrait = -1
	_update_responsive_layout(true)


func debug_apply_snapshot(snapshot: Dictionary) -> void:
	_playing = true
	_has_welcome = true
	_role = str(snapshot.get("role", "p1"))
	var patched := snapshot.duplicate(true)
	patched["type"] = "state"
	patched["marker"] = ProtocolType.BUILD
	patched["room"] = _room_code
	_show_session_shell()
	_last_snapshot_seq = -1
	_handle_packet(JSON.stringify(patched))


# --- 房间码、昵称与会话持久化 ---

func _resolve_room_code() -> String:
	var requested := _sanitize_room(_query_parameter("room") if OS.has_feature("web") else OS.get_environment("TANGDOU_ROOM"))
	if requested.length() >= 4:
		_resume_token = _load_resume_token(requested)
		return requested
	var generated := _generate_room_code()
	if OS.has_feature("web"):
		_write_room_url(generated)
	_resume_token = _load_resume_token(generated)
	return generated


func _generate_room_code() -> String:
	var alphabet := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var code := ""
	for _i: int in 6:
		code += alphabet.substr(rng.randi_range(0, alphabet.length() - 1), 1)
	return code


func _sanitize_room(value: String) -> String:
	return WebClipboard.extract_room_code(value)


func _query_parameter(param_name: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var script := "new URLSearchParams(location.search).get('%s') || ''" % param_name
	return str(JavaScriptBridge.eval(script, true))


func _now_unix_sec() -> int:
	return int(Time.get_unix_time_from_system())


func _load_resume_token(room: String, endpoint_override: String = "") -> String:
	var clean_room := _sanitize_room(room)
	if clean_room.length() < 4:
		return ""
	var expected_endpoint := endpoint_override if not endpoint_override.is_empty() else _connection.endpoint
	var now_sec := _now_unix_sec()
	if OS.has_feature("web"):
		var key := JSON.stringify("tangdou_resume_" + clean_room)
		var raw := str(JavaScriptBridge.eval(
			"(() => { try { const k = %s; const lv = localStorage.getItem(k); if (lv) return lv; const sv = sessionStorage.getItem(k); if (sv) { localStorage.setItem(k, sv); sessionStorage.removeItem(k); return sv; } return ''; } catch { return ''; } })()" % key,
			true
		))
		var parser := JSON.new()
		if parser.parse(raw) != OK or not parser.data is Dictionary:
			return ""
		var rec: Dictionary = parser.data
		var exp_sec := int(rec.get("expires_at", 0))
		if exp_sec > 0 and now_sec > exp_sec:
			JavaScriptBridge.eval("(() => { try { localStorage.removeItem(%s); } catch {} })()" % key, true)
			return ""
		var saved_ep := str(rec.get("endpoint", ""))
		if not expected_endpoint.is_empty() and not saved_ep.is_empty() and saved_ep != expected_endpoint:
			return ""
		return str(rec.get("token", ""))

	var saved_map: Variant = SaveStore.get_value("net.resume_tokens", {})
	if not saved_map is Dictionary:
		return ""
	var rec_raw: Variant = (saved_map as Dictionary).get(clean_room, null)
	if not rec_raw is Dictionary:
		return ""
	var rec: Dictionary = rec_raw
	var exp_sec := int(rec.get("expires_at", 0))
	if exp_sec > 0 and now_sec > exp_sec:
		var next_map := (saved_map as Dictionary).duplicate(true)
		next_map.erase(clean_room)
		SaveStore.set_value("net.resume_tokens", next_map)
		return ""
	var saved_ep := str(rec.get("endpoint", ""))
	if not expected_endpoint.is_empty() and not saved_ep.is_empty() and saved_ep != expected_endpoint:
		return ""
	return str(rec.get("token", ""))


func _store_resume_token() -> void:
	if _room_code.length() < 4 or _resume_token.is_empty() or _role not in ["p1", "p2"]:
		return
	var now_sec := _now_unix_sec()
	var rec := {
		"room": _room_code,
		"endpoint": _connection.endpoint,
		"token": _resume_token,
		"role": _role,
		"updated_at": now_sec,
		"expires_at": now_sec + _resume_ttl_sec,
	}
	if OS.has_feature("web"):
		var key := JSON.stringify("tangdou_resume_" + _room_code)
		var value := JSON.stringify(JSON.stringify(rec))
		JavaScriptBridge.eval("(() => { try { localStorage.setItem(%s, %s); sessionStorage.removeItem(%s); } catch {} })()" % [key, value, key], true)
		return
	var saved_map: Variant = SaveStore.get_value("net.resume_tokens", {})
	var next_map: Dictionary = (saved_map as Dictionary).duplicate(true) if saved_map is Dictionary else {}
	next_map[_room_code] = rec
	for k: String in next_map.keys():
		var item: Variant = next_map[k]
		if item is Dictionary and int((item as Dictionary).get("expires_at", 0)) > 0 and now_sec > int((item as Dictionary).get("expires_at", 0)):
			next_map.erase(k)
	SaveStore.set_value("net.resume_tokens", next_map)


func _sync_recent_match_record(phase: String) -> void:
	if _role not in ["p1", "p2"] or _room_code.length() < 4:
		return
	if phase == "finished":
		_clear_recent_match()
		return
	if phase not in ["lobby", "prep", "rps", "battle"]:
		return
	var now_sec := _now_unix_sec()
	var rec := {
		"room": _room_code,
		"endpoint": _connection.endpoint,
		"phase": phase,
		"role": _role,
		"updated_at": now_sec,
		"expires_at": now_sec + _resume_ttl_sec,
	}
	if OS.has_feature("web"):
		var value := JSON.stringify(JSON.stringify(rec))
		JavaScriptBridge.eval("(() => { try { localStorage.setItem('tangdou_recent_match', %s); } catch {} })()" % value, true)
	else:
		SaveStore.set_value("net.recent_match", rec)
	_store_resume_token()


func _load_recent_match() -> Dictionary:
	var now_sec := _now_unix_sec()
	var rec: Dictionary = {}
	if OS.has_feature("web"):
		var raw := str(JavaScriptBridge.eval("(() => { try { return localStorage.getItem('tangdou_recent_match') || ''; } catch { return ''; } })()", true))
		var parser := JSON.new()
		if parser.parse(raw) == OK and parser.data is Dictionary:
			rec = parser.data
	else:
		var raw_native: Variant = SaveStore.get_value("net.recent_match", {})
		if raw_native is Dictionary:
			rec = raw_native
	if rec.is_empty():
		return {}
	var room := _sanitize_room(str(rec.get("room", "")))
	var exp_sec := int(rec.get("expires_at", 0))
	if room.length() < 4 or (exp_sec > 0 and now_sec > exp_sec):
		_clear_recent_match()
		return {}
	if _load_resume_token(room, str(rec.get("endpoint", ""))).is_empty():
		_clear_recent_match()
		return {}
	return rec


func _clear_recent_match() -> void:
	_recent_match_room = ""
	if OS.has_feature("web"):
		JavaScriptBridge.eval("(() => { try { localStorage.removeItem('tangdou_recent_match'); } catch {} })()", true)
	else:
		SaveStore.set_value("net.recent_match", {})


func _refresh_recent_match_card() -> void:
	if _recent_match_card == null:
		return
	var rec := _load_recent_match()
	if rec.is_empty():
		_recent_match_room = ""
		_recent_match_card.visible = false
		return
	_recent_match_room = _sanitize_room(str(rec.get("room", "")))
	var phase := str(rec.get("phase", "lobby"))
	var phase_label := I18n.t("phase." + phase)
	_recent_match_label.text = "未结束的对局：房间 %s · %s" % [_recent_match_room, phase_label]
	_recent_match_card.visible = true


func _on_resume_recent_match() -> void:
	if _recent_match_room.length() < 4:
		_refresh_recent_match_card()
		return
	_room_code = _recent_match_room
	_room_input.text = _room_code
	_start_game()


func _write_room_url(room: String) -> void:
	JavaScriptBridge.eval("(() => { const u = new URL(location.href); u.searchParams.set('room', %s); history.replaceState(null, '', u); })()" % JSON.stringify(room), true)


func _load_saved_name() -> String:
	var saved := str(SaveStore.get_value("player.name", "")).strip_edges()
	if not saved.is_empty():
		return saved
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "糖豆玩家%02d" % rng.randi_range(10, 99)


func _save_player_name(value: String) -> void:
	SaveStore.set_value("player.name", value)
