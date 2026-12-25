extends RefCounted
## 集中管理「一页」的配色、字体与通用样式。

const LIGHT: Dictionary = {
	"bg": Color("f8f4ed"),
	"sidebar": Color("f0eae0"),
	"hover": Color("e9e1d5"),
	"selected": Color("e3d8c8"),
	"input": Color("e8e1d6"),
	"border": Color("ded5c7"),
	"hairline": Color("e7dfd3"),
	"text": Color("2a251f"),
	"secondary": Color("6b6258"),
	"muted": Color("978d80"),
	"placeholder": Color("a99f92"),
	"accent": Color("b4583b"),
	"accent_hover": Color("a44d32"),
	"accent_pressed": Color("91412a"),
	"accent_on": Color("fff9f2"),
	"accent_soft": Color(0.706, 0.345, 0.231, 0.11),
	"danger": Color("b3473b"),
	"danger_soft": Color(0.702, 0.278, 0.231, 0.10),
	"saved": Color("6f8b6a"),
	"scrollbar": Color(0.42, 0.38, 0.32, 0.30),
	"scrollbar_hover": Color(0.42, 0.38, 0.32, 0.48),
	"toast_bg": Color("2c2621"),
	"toast_text": Color("f8f2e9"),
	"toast_secondary": Color(0.973, 0.949, 0.914, 0.62),
	"toast_hover": Color(1.0, 1.0, 1.0, 0.10),
	"toast_accent": Color("f0a986"),
	"shadow": Color(0.18, 0.14, 0.10, 0.22),
	"tooltip_bg": Color("2c2621"),
	"tooltip_fg": Color("f8f2e9"),
	"tooltip_border": Color(1.0, 1.0, 1.0, 0.04),
}

const DARK: Dictionary = {
	"bg": Color("1b1a18"),
	"sidebar": Color("151412"),
	"hover": Color("22201d"),
	"selected": Color("2c2824"),
	"input": Color("23211e"),
	"border": Color("322e29"),
	"hairline": Color("2a2723"),
	"text": Color("efe8dd"),
	"secondary": Color("b4aa9c"),
	"muted": Color("81786c"),
	"placeholder": Color("766e63"),
	"accent": Color("e18c69"),
	"accent_hover": Color("ea9b7a"),
	"accent_pressed": Color("d37e5b"),
	"accent_on": Color("26150f"),
	"accent_soft": Color(0.882, 0.549, 0.412, 0.14),
	"danger": Color("e28176"),
	"danger_soft": Color(0.886, 0.506, 0.463, 0.13),
	"saved": Color("91ac89"),
	"scrollbar": Color(0.85, 0.80, 0.73, 0.22),
	"scrollbar_hover": Color(0.85, 0.80, 0.73, 0.40),
	"toast_bg": Color("ede6da"),
	"toast_text": Color("231f1b"),
	"toast_secondary": Color(0.137, 0.122, 0.106, 0.65),
	"toast_hover": Color(0.0, 0.0, 0.0, 0.07),
	"toast_accent": Color("a64e32"),
	"shadow": Color(0.0, 0.0, 0.0, 0.40),
	"tooltip_bg": Color("ede6da"),
	"tooltip_fg": Color("231f1b"),
	"tooltip_border": Color(0.0, 0.0, 0.0, 0.05),
}

const SANS_NAMES: Array[String] = [
	"Noto Sans SC",
	"Microsoft YaHei UI",
	"Microsoft YaHei",
	"PingFang SC",
	"Noto Sans CJK SC",
	"Source Han Sans SC",
	"Hiragino Sans GB",
	"sans-serif",
]

const SERIF_NAMES: Array[String] = [
	"Noto Serif SC",
	"Songti SC",
	"Noto Serif CJK SC",
	"Source Han Serif SC",
	"STSong",
	"SimSun",
	"serif",
]


static func palette(mode: String) -> Dictionary:
	return DARK if mode == "dark" else LIGHT


static func make_fonts() -> Dictionary:
	return {
		"sans": _make_font(SANS_NAMES, 400),
		"sans_medium": _make_font(SANS_NAMES, 500),
		"sans_semibold": _make_font(SANS_NAMES, 600),
		"sans_bold": _make_font(SANS_NAMES, 700),
		"serif": _make_font(SERIF_NAMES, 600),
		"serif_bold": _make_font(SERIF_NAMES, 700),
	}


static func _make_font(names: Array[String], weight: int) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(names)
	font.font_weight = weight
	font.allow_system_fallback = true
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	font.hinting = TextServer.HINTING_LIGHT
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return font


static func make_theme(p: Dictionary, fonts: Dictionary) -> Theme:
	var t := Theme.new()
	t.default_font = fonts["sans"]
	t.default_font_size = 14

	# Label 默认使用正文色与无衬线字体，个别节点再覆盖。
	t.set_font("font", "Label", fonts["sans"])
	t.set_font_size("font_size", "Label", 14)
	t.set_color("font_color", "Label", p["text"])

	# Button 只提供安全兜底，各按钮的专用样式在 main.gd 中覆盖。
	t.set_font("font", "Button", fonts["sans_medium"])
	t.set_font_size("font_size", "Button", 14)
	t.set_color("font_color", "Button", p["text"])
	t.set_color("font_hover_color", "Button", p["text"])
	t.set_color("font_pressed_color", "Button", p["text"])
	t.set_color("font_focus_color", "Button", p["text"])
	t.set_color("font_disabled_color", "Button", Color(p["muted"], 0.6))

	# 行内输入框与多行编辑器的默认基础值。
	t.set_font("font", "LineEdit", fonts["sans"])
	t.set_font_size("font_size", "LineEdit", 14)
	t.set_color("font_color", "LineEdit", p["text"])
	t.set_color("caret_color", "LineEdit", p["accent"])
	t.set_color("selection_color", "LineEdit", p["accent_soft"])
	t.set_font("font", "TextEdit", fonts["sans"])
	t.set_font_size("font_size", "TextEdit", 16)
	t.set_color("font_color", "TextEdit", p["text"])
	t.set_color("caret_color", "TextEdit", p["accent"])
	t.set_color("selection_color", "TextEdit", p["accent_soft"])

	# 极简滚动条：无箭头、无轨道，只保留细圆角滑块。
	var v_scroll := flat_box(Color.TRANSPARENT, 0)
	v_scroll.content_margin_left = 4.0
	v_scroll.content_margin_right = 4.0
	var h_scroll := flat_box(Color.TRANSPARENT, 0)
	h_scroll.content_margin_top = 4.0
	h_scroll.content_margin_bottom = 4.0
	var grabber := flat_box(p["scrollbar"], 4)
	grabber.content_margin_left = 4.0
	grabber.content_margin_right = 4.0
	grabber.content_margin_top = 4.0
	grabber.content_margin_bottom = 4.0
	var grabber_hover := flat_box(p["scrollbar_hover"], 4)
	grabber_hover.content_margin_left = 4.0
	grabber_hover.content_margin_right = 4.0
	grabber_hover.content_margin_top = 4.0
	grabber_hover.content_margin_bottom = 4.0
	var grabber_pressed := flat_box(p["muted"], 4)
	grabber_pressed.content_margin_left = 4.0
	grabber_pressed.content_margin_right = 4.0
	grabber_pressed.content_margin_top = 4.0
	grabber_pressed.content_margin_bottom = 4.0

	for type_name in ["VScrollBar", "HScrollBar"]:
		var track: StyleBoxFlat = v_scroll if type_name == "VScrollBar" else h_scroll
		t.set_stylebox("scroll", type_name, track)
		t.set_stylebox("scroll_focus", type_name, track)
		t.set_stylebox("grabber", type_name, grabber)
		t.set_stylebox("grabber_highlight", type_name, grabber_hover)
		t.set_stylebox("grabber_pressed", type_name, grabber_pressed)

	# 提示气泡
	t.set_stylebox("panel", "TooltipPanel", flat_box(p["tooltip_bg"], 8, p["tooltip_border"], 1, 10.0, 6.0))
	t.set_font("font", "TooltipLabel", fonts["sans"])
	t.set_font_size("font_size", "TooltipLabel", 12)
	t.set_color("font_color", "TooltipLabel", p["tooltip_fg"])

	return t


## 纯色圆角样式盒，可带描边与内边距。
static func flat_box(
	bg: Color,
	radius: int,
	border_color: Color = Color.TRANSPARENT,
	border_width: int = 0,
	padding_h: float = 0.0,
	padding_v: float = 0.0
) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.anti_aliasing = true
	box.set_corner_radius_all(radius)
	if border_width > 0:
		box.set_border_width_all(border_width)
		box.border_color = border_color
	box.content_margin_left = padding_h
	box.content_margin_right = padding_h
	box.content_margin_top = padding_v
	box.content_margin_bottom = padding_v
	return box


## 只保留内边距的透明样式盒。
static func empty_box(padding_h: float = 0.0, padding_v: float = 0.0) -> StyleBoxEmpty:
	var box := StyleBoxEmpty.new()
	box.content_margin_left = padding_h
	box.content_margin_right = padding_h
	box.content_margin_top = padding_v
	box.content_margin_bottom = padding_v
	return box


## 小型圆形状态点。
static func dot_box(color: Color, diameter: int) -> StyleBoxFlat:
	return flat_box(color, int(ceil(diameter * 0.5)))
