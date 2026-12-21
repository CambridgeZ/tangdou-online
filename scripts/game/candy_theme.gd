class_name CandyTheme
extends RefCounted

const GameFonts := preload("res://scripts/manus/game_fonts.gd")

const FONT_REGULAR_PATH := "res://assets/template/fonts/ui_regular.tres"
const FONT_MEDIUM_PATH := "res://assets/template/fonts/ui_medium.tres"
const FONT_BOLD_PATH := "res://assets/template/fonts/ui_bold.tres"
const FONT_TITLE_PATH := "res://assets/template/fonts/display/pong_title.tres"
const FONT_TITLE_TRACKED_PATH := "res://assets/template/fonts/display/pong_title_tracked.tres"
const FONT_CODE_PATH := "res://assets/template/fonts/display/pong_code.tres"
const FONT_SCORE_PATH := "res://assets/template/fonts/display/pong_score.tres"
const FONT_CAPTION_PATH := "res://assets/template/fonts/display/pong_caption.tres"

const TEX_TABLE_BG := "res://assets/ui/table_bg.png"
const TEX_FAVICON := "res://assets/share/favicon.png"
const TEX_BEAN_RED := "res://assets/beans/bean_red.png"
const TEX_BEAN_GREEN := "res://assets/beans/bean_green.png"
const TEX_BEAN_BLUE := "res://assets/beans/bean_blue.png"
const TEX_BEAN_YELLOW := "res://assets/beans/bean_yellow.png"
const TEX_BEAN_BROWN := "res://assets/beans/bean_brown.png"
const TEX_BEAN_MYSTERY := "res://assets/beans/bean_mystery.png"
const TEX_RPS_ROCK := "res://assets/rps/rps_rock.png"
const TEX_RPS_PAPER := "res://assets/rps/rps_paper.png"
const TEX_RPS_SCISSORS := "res://assets/rps/rps_scissors.png"

const COLOR_INK := Color("3c2618")
const COLOR_MUTED := Color("765640")
const COLOR_CREAM := Color("fffdf8")
const COLOR_WARM_PANEL := Color("fff3e0")
const COLOR_WARM_BORDER := Color("e6c8a8")
const COLOR_GOLD := Color("ffc928")
const COLOR_GOLD_DARK := Color("c98b00")
const COLOR_MINT := Color("34c769")
const COLOR_CORAL := Color("ff6b57")
const COLOR_SKY := Color("3399ff")
const COLOR_LAVENDER := Color("9b72f2")
const COLOR_LAVENDER_BG := Color("f3ecff")
const COLOR_SHADOW := Color(0.235, 0.149, 0.094, 0.22)

const BEAN_META := {
	"red": {
		"name": "红豆",
		"short": "红",
		"color": Color("ff5252"),
		"bg": Color("ffeae9"),
		"text": Color("a61c1c"),
		"tex": TEX_BEAN_RED,
	},
	"green": {
		"name": "绿豆",
		"short": "绿",
		"color": Color("34c769"),
		"bg": Color("e6faee"),
		"text": Color("156b35"),
		"tex": TEX_BEAN_GREEN,
	},
	"blue": {
		"name": "蓝豆",
		"short": "蓝",
		"color": Color("3399ff"),
		"bg": Color("e6f3ff"),
		"text": Color("0d4d8f"),
		"tex": TEX_BEAN_BLUE,
	},
	"yellow": {
		"name": "黄豆",
		"short": "黄",
		"color": Color("ffc928"),
		"bg": Color("fff8db"),
		"text": Color("855800"),
		"tex": TEX_BEAN_YELLOW,
	},
	"brown": {
		"name": "褐豆",
		"short": "褐",
		"color": Color("9a5d2a"),
		"bg": Color("f5e9de"),
		"text": Color("583113"),
		"tex": TEX_BEAN_BROWN,
	},
}

const RPS_META := {
	"rock": {"name": "石头", "color": Color("ff6b57"), "bg": Color("ffede9"), "tex": TEX_RPS_ROCK},
	"scissors": {"name": "剪刀", "color": Color("3399ff"), "bg": Color("e7f3ff"), "tex": TEX_RPS_SCISSORS},
	"paper": {"name": "布", "color": Color("34c769"), "bg": Color("e7faee"), "tex": TEX_RPS_PAPER},
}

static var _tex_cache: Dictionary = {}
static var _font_cache: Dictionary = {}


static func get_tex(path: String) -> Texture2D:
	if not _tex_cache.has(path):
		_tex_cache[path] = load(path) as Texture2D
	return _tex_cache[path]


static func get_bean_tex(color_id: String) -> Texture2D:
	if BEAN_META.has(color_id):
		return get_tex(str(BEAN_META[color_id].tex))
	return get_tex(TEX_BEAN_MYSTERY)


static func get_rps_tex(choice: String) -> Texture2D:
	if RPS_META.has(choice):
		return get_tex(str(RPS_META[choice].tex))
	return get_tex(TEX_BEAN_MYSTERY)


static func get_font(path: String) -> Font:
	if not _font_cache.has(path):
		_font_cache[path] = load(path) as Font
	return _font_cache[path]


static func clean_name(raw: String, fallback: String) -> String:
	var font := get_font(FONT_MEDIUM_PATH)
	var cleaned := GameFonts.clean_text(raw, font).strip_edges()
	return cleaned if not cleaned.is_empty() else fallback


static func make_panel(bg: Color = COLOR_CREAM, border: Color = COLOR_INK, radius: int = 18, border_width: int = 3, pad: int = 16, shadow_y: int = 5) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(pad)
	if shadow_y > 0:
		box.shadow_color = COLOR_SHADOW
		box.shadow_size = 2
		box.shadow_offset = Vector2(0.0, float(shadow_y))
	return box


static func make_pill(bg: Color, border: Color = COLOR_INK, pad_x: int = 14, pad_y: int = 6) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(2)
	box.set_corner_radius_all(999)
	box.content_margin_left = pad_x
	box.content_margin_right = pad_x
	box.content_margin_top = pad_y
	box.content_margin_bottom = pad_y
	return box


static func style_button(button: Button, bg: Color, text_color: Color = COLOR_INK, font_size: int = 16, radius: int = 14, pad_x: int = 18, pad_y: int = 10) -> void:
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", get_font(FONT_BOLD_PATH))
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", text_color)
	button.add_theme_color_override("font_hover_color", text_color)
	button.add_theme_color_override("font_pressed_color", text_color)
	button.add_theme_color_override("font_focus_color", text_color)
	button.add_theme_color_override("font_disabled_color", Color(text_color, 0.45))

	var normal := make_panel(bg, COLOR_INK, radius, 3, 0, 4)
	normal.content_margin_left = pad_x
	normal.content_margin_right = pad_x
	normal.content_margin_top = pad_y
	normal.content_margin_bottom = pad_y

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.08)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.08)
	pressed.shadow_offset = Vector2(0.0, 1.0)
	pressed.content_margin_top = pad_y + 2
	pressed.content_margin_bottom = maxf(2.0, float(pad_y) - 2.0)

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(bg.lerp(Color("e6ddd4"), 0.55), 0.78)
	disabled.border_color = Color(COLOR_INK, 0.35)
	disabled.shadow_size = 0
	disabled.shadow_offset = Vector2.ZERO

	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = COLOR_SKY
	focus.set_border_width_all(4)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", focus)


static func make_label(text_value: String, font_size: int = 16, color: Color = COLOR_INK, font_path: String = FONT_MEDIUM_PATH) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_override("font", get_font(font_path))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


static func make_texture_rect(tex: Texture2D, min_size: Vector2) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = tex
	rect.custom_minimum_size = min_size
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


static func format_ms(ms: int) -> String:
	var total_sec := maxi(0, ceili(float(ms) / 1000.0))
	var minutes := total_sec / 60
	var seconds := total_sec % 60
	return "%02d:%02d" % [minutes, seconds]
