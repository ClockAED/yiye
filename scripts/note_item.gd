extends PanelContainer
## 侧栏中的单条笔记：标题、单行摘要与相对更新时间。

signal note_chosen(note_id: String)

const AppTheme = preload("res://scripts/app_theme.gd")

var note_id: String = ""

var _selected := false
var _hovered := false
var _dragging := false
var _palette: Dictionary = {}
var _title_label: Label
var _preview_label: Label
var _time_label: Label


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 62
	mouse_filter = Control.MOUSE_FILTER_PASS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	focus_entered.connect(_on_focus_changed)
	focus_exited.connect(_on_focus_changed)


func setup(
	note: Dictionary,
	selected: bool,
	time_text: String,
	preview_text: String,
	palette: Dictionary,
	fonts: Dictionary,
	dragging: bool = false
) -> void:
	_selected = selected
	_dragging = dragging
	_palette = palette
	note_id = str(note["id"])
	name = "NoteItem_" + note_id

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 13)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 9)
	margin.add_theme_constant_override("margin_bottom", 9)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 3)
	margin.add_child(vbox)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 8)
	vbox.add_child(top)

	var title_text := str(note.get("title", "")).strip_edges()
	if title_text.is_empty():
		title_text = "无标题笔记"
	_title_label = Label.new()
	_title_label.text = title_text
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.clip_text = true
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_label.add_theme_font_override("font", fonts["sans_medium"])
	_title_label.add_theme_font_size_override("font_size", 14)
	top.add_child(_title_label)

	_time_label = Label.new()
	_time_label.text = time_text
	_time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_time_label.add_theme_font_override("font", fonts["sans"])
	_time_label.add_theme_font_size_override("font_size", 11)
	_time_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(_time_label)

	_preview_label = Label.new()
	_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_label.clip_text = true
	_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_preview_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_label.add_theme_font_override("font", fonts["sans"])
	_preview_label.add_theme_font_size_override("font_size", 12)
	if preview_text.is_empty():
		_preview_label.text = "暂无内容"
		_preview_label.add_theme_color_override("font_color", palette["muted"])
	else:
		_preview_label.text = preview_text
		_preview_label.add_theme_color_override("font_color", palette["secondary"])
	vbox.add_child(_preview_label)

	tooltip_text = title_text
	_apply_style()


func _apply_style() -> void:
	if _palette.is_empty():
		return
	var active := _selected or has_focus() or _dragging
	var bg := Color.TRANSPARENT
	if _dragging:
		bg = _palette["selected"]
	elif _selected:
		bg = _palette["selected"]
	elif _hovered or has_focus():
		bg = _palette["hover"]

	var box := AppTheme.flat_box(bg, 10)
	box.content_margin_left = 0.0
	box.content_margin_right = 0.0
	box.content_margin_top = 0.0
	box.content_margin_bottom = 0.0
	if active:
		box.border_width_left = 4 if _dragging else 3
		box.border_color = _palette["accent"]
	if _dragging:
		# 拖动中的笔记稍微抬起，便于与其它条目区分。
		box.shadow_color = Color(_palette["accent"], 0.22)
		box.shadow_size = 6
		box.shadow_offset = Vector2(0, 2)
	add_theme_stylebox_override("panel", box)

	if _title_label:
		_title_label.add_theme_color_override("font_color", _palette["text"])
	if _time_label:
		_time_label.add_theme_color_override("font_color", _palette["muted"])


func _gui_input(event: InputEvent) -> void:
	# 鼠标与触摸的点击、长按拖动由 main.gd 统一处理（需要跨条目与自动滚动）；这里只保留键盘激活。
	if event.is_action_pressed("ui_accept"):
		note_chosen.emit(note_id)
		accept_event()


func _on_mouse_entered() -> void:
	_hovered = true
	_apply_style()


func _on_mouse_exited() -> void:
	_hovered = false
	_apply_style()


func _on_focus_changed() -> void:
	_apply_style()
