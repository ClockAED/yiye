extends PanelContainer
## 底部浮层：用于「撤销删除」，也用于无需操作即可自动消失的提示。

signal undo_requested
signal expired

const AppTheme = preload("res://scripts/app_theme.gd")

const UNDO_DURATION := 5.0
const NOTICE_DURATION := 4.0
const LINE_INSET := 18.0
const LINE_BOTTOM := 5.0

var _remaining := 0.0
var _duration := 1.0
var _active := false
var _has_undo := false
var _palette: Dictionary = {}

var _message_label: Label
var _undo_button: Button
var _built := false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)


func apply_palette(palette: Dictionary, fonts: Dictionary) -> void:
	_ensure_built()
	_apply_palette(palette, fonts)


func start_undo(message: String, palette: Dictionary, fonts: Dictionary) -> void:
	_ensure_built()
	_apply_palette(palette, fonts)
	_has_undo = true
	_undo_button.visible = true
	_start(message, UNDO_DURATION)


func start_notice(message: String, palette: Dictionary, fonts: Dictionary, duration: float = NOTICE_DURATION) -> void:
	_ensure_built()
	_apply_palette(palette, fonts)
	_has_undo = false
	_undo_button.visible = false
	_start(message, maxf(duration, 0.5))


func dismiss() -> void:
	if not _active:
		return
	_active = false
	_remaining = 0.0
	set_process(false)
	visible = false
	queue_redraw()


func is_active() -> bool:
	return _active


func _start(message: String, duration: float) -> void:
	_message_label.text = message
	_duration = duration
	_remaining = duration
	_active = true
	visible = true
	set_process(true)
	reset_size()
	queue_redraw()


func _ensure_built() -> void:
	if _built:
		return
	_built = true

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 13)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	_message_label = Label.new()
	_message_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_message_label)

	_undo_button = Button.new()
	_undo_button.text = "撤销"
	_undo_button.focus_mode = Control.FOCUS_ALL
	_undo_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_undo_button.pressed.connect(_on_undo_pressed)
	row.add_child(_undo_button)


func _apply_palette(palette: Dictionary, fonts: Dictionary) -> void:
	_palette = palette
	if not _built:
		return

	var panel_box := AppTheme.flat_box(palette["toast_bg"], 14, palette["tooltip_border"], 1)
	panel_box.shadow_color = palette["shadow"]
	panel_box.shadow_size = 14
	panel_box.shadow_offset = Vector2(0, 5)
	add_theme_stylebox_override("panel", panel_box)

	_message_label.add_theme_font_override("font", fonts["sans"])
	_message_label.add_theme_font_size_override("font_size", 14)
	_message_label.add_theme_color_override("font_color", palette["toast_text"])

	var normal := AppTheme.flat_box(Color.TRANSPARENT, 8, Color.TRANSPARENT, 0, 11.0, 6.0)
	var hover := AppTheme.flat_box(palette["toast_hover"], 8, Color.TRANSPARENT, 0, 11.0, 6.0)
	var pressed := AppTheme.flat_box(palette["toast_hover"], 8, Color.TRANSPARENT, 0, 11.0, 6.0)
	var focus := AppTheme.flat_box(Color.TRANSPARENT, 9, palette["toast_accent"], 2)
	focus.set_expand_margin_all(1.0)
	_undo_button.add_theme_stylebox_override("normal", normal)
	_undo_button.add_theme_stylebox_override("hover", hover)
	_undo_button.add_theme_stylebox_override("pressed", pressed)
	_undo_button.add_theme_stylebox_override("focus", focus)
	_undo_button.add_theme_font_override("font", fonts["sans_bold"])
	_undo_button.add_theme_font_size_override("font_size", 14)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		_undo_button.add_theme_color_override(color_name, palette["toast_accent"])
	_undo_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	queue_redraw()


func _process(delta: float) -> void:
	if not _active:
		return
	_remaining -= delta
	if _remaining <= 0.0:
		_finish_expired()
	else:
		queue_redraw()


func _finish_expired() -> void:
	_active = false
	_remaining = 0.0
	set_process(false)
	visible = false
	queue_redraw()
	expired.emit()


func _on_undo_pressed() -> void:
	if not _active:
		return
	_active = false
	_remaining = 0.0
	set_process(false)
	visible = false
	queue_redraw()
	undo_requested.emit()


func _draw() -> void:
	if _palette.is_empty():
		return
	var left := LINE_INSET
	var right := size.x - LINE_INSET
	if right <= left:
		return
	var y := size.y - LINE_BOTTOM
	var track := Color(_palette["toast_text"], 0.14)
	draw_line(Vector2(left, y), Vector2(right, y), track, 2.0, true)
	draw_circle(Vector2(left, y), 1.0, track)
	draw_circle(Vector2(right, y), 1.0, track)
	if not _active:
		return
	var progress := clampf(_remaining / _duration, 0.0, 1.0)
	if progress <= 0.0:
		return
	var fill_color: Color = Color(_palette["toast_accent"], 0.9)
	var end_x := left + (right - left) * progress
	draw_line(Vector2(left, y), Vector2(end_x, y), fill_color, 2.0, true)
	draw_circle(Vector2(left, y), 1.0, fill_color)
	draw_circle(Vector2(end_x, y), 1.0, fill_color)
