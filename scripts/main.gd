extends Control
## 「一页」主界面：负责布局、主题、编辑交互与自动保存调度。

const NoteStoreScript = preload("res://scripts/note_store.gd")
const AppTheme = preload("res://scripts/app_theme.gd")
const NoteItem = preload("res://scripts/note_item.gd")
const UndoToast = preload("res://scripts/undo_toast.gd")

const ICON_PLUS = preload("res://assets/icons/plus.svg")
const ICON_SEARCH = preload("res://assets/icons/search.svg")
const ICON_CLOSE = preload("res://assets/icons/close.svg")
const ICON_TRASH = preload("res://assets/icons/trash.svg")
const ICON_MOON = preload("res://assets/icons/moon.svg")
const ICON_SUN = preload("res://assets/icons/sun.svg")
const ICON_BACK = preload("res://assets/icons/back.svg")
const ICON_LOCK = preload("res://assets/icons/lock.svg")
const ICON_LOGO = preload("res://assets/icons/logo.svg")
const ICON_ILLUSTRATION = preload("res://assets/illustrations/paper_pen.svg")

const SETTINGS_PATH := "user://settings.cfg"
const SAVE_DEBOUNCE_MS := 650
const MOBILE_BREAKPOINT := 720.0
const SIDEBAR_WIDTH := 284
const CONTENT_MAX_WIDTH := 660.0
const TOAST_BOTTOM_MARGIN_DESKTOP := 26.0
const TOAST_BOTTOM_MARGIN_MOBILE := 22.0
const WIDGET_PLUGIN_NAME := "YiyeWidget"
const WIDGET_NOTE_LIMIT := 5
const WIDGET_PREVIEW_CHARS := 120
const WIDGET_PENDING_POLL_SEC := 0.35
const WIDGET_PENDING_FILE := "user://yiye_widget_pending.txt"
const LIST_LONG_PRESS_SEC := 0.42
const LIST_DRAG_SLOP := 12.0
const LIST_DRAG_SCROLL_EDGE := 44.0
const LIST_DRAG_SCROLL_MAX_SPEED := 560.0

enum SaveState { SAVED, SAVING, ERROR }

var _store
var _fonts: Dictionary = {}
var _palette: Dictionary = {}
var _theme_mode := "light"

var _current_id := ""
var _search_query := ""
var _search_focused := false
var _save_state: int = SaveState.SAVED
var _dirty := false
var _save_deadline_ms := 0
var _initialized := false

var _is_narrow := false
var _responsive_ready := false
var _mobile_view := "list"
var _empty_mode := "notes"
var _deleted_snapshot: Dictionary = {}

# Android 桌面小部件（仅在 Android 上由原生插件提供；其它平台为 null）
var _widget_plugin = null
var _widget_open_check_queued := false
var _widget_poll_elapsed := 0.0

# 主界面列表的长按拖动排序
var _press_note_id := ""
var _press_origin := Vector2.ZERO
var _press_elapsed := 0.0
var _press_drag_allowed := false
var _drag_active := false
var _drag_note_id := ""
var _drag_pointer := Vector2.ZERO
var _drag_original_order: Array = []
var _drag_changed := false
var _manual_scroll_active := false
var _manual_scroll_remainder := 0.0
var _gesture_last_pointer := Vector2.ZERO

# 基础布局
var _bg: ColorRect
var _root_hbox: HBoxContainer
var _sidebar: PanelContainer
var _divider: ColorRect
var _editor: PanelContainer

# 侧栏
var _side_margin: MarginContainer
var _logo_rect: TextureRect
var _brand_label: Label
var _theme_btn: Button
var _new_btn: Button
var _new_btn_icon: TextureRect
var _new_btn_label: Label
var _search_panel: PanelContainer
var _search_icon: TextureRect
var _search_edit: LineEdit
var _search_clear_btn: Button
var _list_holder: Control
var _list_scroll: ScrollContainer
var _note_list: VBoxContainer
var _list_empty: CenterContainer
var _empty_box: VBoxContainer
var _empty_icon: TextureRect
var _empty_title: Label
var _empty_caption: Label
var _empty_btn: Button
var _footer_icon: TextureRect
var _footer_label: Label

# 编辑区
var _topbar: MarginContainer
var _back_btn: Button
var _status_box: HBoxContainer
var _status_dot: Panel
var _status_label: Label
var _count_label: Label
var _delete_btn: Button
var _editor_stage: Control
var _editor_margin: MarginContainer
var _title_edit: LineEdit
var _editor_rule: ColorRect
var _body_edit: TextEdit
var _welcome: CenterContainer
var _welcome_vbox: VBoxContainer
var _welcome_icon: TextureRect
var _welcome_title: Label
var _welcome_caption: Label
var _welcome_btn: Button

var _toast


func _ready() -> void:
	set_process(true)
	get_tree().auto_accept_quit = false
	get_tree().quit_on_go_back = false

	_fonts = AppTheme.make_fonts()
	_theme_mode = _load_theme_setting()
	_palette = AppTheme.palette(_theme_mode)
	_widget_plugin = _resolve_widget_plugin()

	_build_ui()

	_store = NoteStoreScript.new()
	var loaded: bool = _store.load_notes()

	# 恢复上次打开的笔记；没有记录时选择最近编辑的一条。
	if _store.note_count() > 0:
		if _store.has_note(_store.last_opened_id):
			_current_id = _store.last_opened_id
		else:
			_current_id = str(_store.all_notes_ordered()[0]["id"])
			_store.last_opened_id = _current_id
	_dirty = false
	_load_current_into_editor()

	_apply_theme()
	_update_responsive(true)

	resized.connect(_on_root_resized)
	_editor.resized.connect(_update_editor_layout)

	if not OS.has_feature("mobile") and _window() != null:
		_window().min_size = Vector2i(360, 560)

	_initialized = true
	_report_startup_messages(loaded)
	# 若本次是由桌面小部件点击启动，直接定位到所点的笔记。
	_consume_widget_open_request()
	_sync_widget_snapshot()


# ===========================================================================
# 界面搭建
# ===========================================================================

func _build_ui() -> void:
	_bg = ColorRect.new()
	_bg.name = "Background"
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)

	_root_hbox = HBoxContainer.new()
	_root_hbox.name = "Layout"
	_root_hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root_hbox.add_theme_constant_override("separation", 0)
	add_child(_root_hbox)

	_build_sidebar()

	_divider = ColorRect.new()
	_divider.name = "Divider"
	_divider.custom_minimum_size.x = 1
	_divider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_hbox.add_child(_divider)

	_build_editor()

	_toast = UndoToast.new()
	_toast.name = "Toast"
	_toast.z_index = 20
	_toast.undo_requested.connect(_on_undo_delete)
	_toast.expired.connect(_on_toast_expired)
	add_child(_toast)


func _build_sidebar() -> void:
	_sidebar = PanelContainer.new()
	_sidebar.name = "Sidebar"
	_sidebar.custom_minimum_size.x = SIDEBAR_WIDTH
	_sidebar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sidebar.size_flags_horizontal = Control.SIZE_FILL
	_root_hbox.add_child(_sidebar)

	_side_margin = MarginContainer.new()
	_side_margin.add_theme_constant_override("margin_left", 16)
	_side_margin.add_theme_constant_override("margin_right", 16)
	_side_margin.add_theme_constant_override("margin_top", 18)
	_side_margin.add_theme_constant_override("margin_bottom", 12)
	_sidebar.add_child(_side_margin)

	var side_vbox := VBoxContainer.new()
	side_vbox.add_theme_constant_override("separation", 0)
	_side_margin.add_child(side_vbox)

	# --- 顶部品牌与主题切换 ---
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 7)
	side_vbox.add_child(header)

	_logo_rect = TextureRect.new()
	_logo_rect.texture = ICON_LOGO
	_logo_rect.custom_minimum_size = Vector2(26, 26)
	_logo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_logo_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_logo_rect)

	_brand_label = Label.new()
	_brand_label.text = "一页"
	_brand_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_brand_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_brand_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_brand_label)

	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_spacer)

	_theme_btn = _make_icon_button(ICON_MOON, "切换到深色主题", 38, 18)
	_theme_btn.pressed.connect(_toggle_theme)
	header.add_child(_theme_btn)

	_add_gap(side_vbox, 16)

	# --- 新建按钮（图标与文字作为整体居中） ---
	_new_btn = Button.new()
	_new_btn.text = ""
	_new_btn.custom_minimum_size.y = 44
	_new_btn.focus_mode = Control.FOCUS_ALL
	_new_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_new_btn.tooltip_text = "新建笔记（Ctrl+N）"
	_new_btn.pressed.connect(_on_new_pressed)
	side_vbox.add_child(_new_btn)

	var new_content := HBoxContainer.new()
	new_content.name = "ButtonContent"
	new_content.alignment = BoxContainer.ALIGNMENT_CENTER
	new_content.add_theme_constant_override("separation", 7)
	new_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	new_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_new_btn.add_child(new_content)

	_new_btn_icon = TextureRect.new()
	_new_btn_icon.texture = ICON_PLUS
	_new_btn_icon.custom_minimum_size = Vector2(18, 18)
	_new_btn_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_new_btn_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_new_btn_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_new_btn_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	new_content.add_child(_new_btn_icon)

	_new_btn_label = Label.new()
	_new_btn_label.text = "新建笔记"
	_new_btn_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_new_btn_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_new_btn_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	new_content.add_child(_new_btn_label)

	_add_gap(side_vbox, 12)

	# --- 搜索框 ---
	_search_panel = PanelContainer.new()
	_search_panel.custom_minimum_size.y = 42
	_search_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_search_panel.gui_input.connect(_on_search_panel_gui_input)
	side_vbox.add_child(_search_panel)

	var search_margin := MarginContainer.new()
	search_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	search_margin.add_theme_constant_override("margin_left", 11)
	search_margin.add_theme_constant_override("margin_right", 4)
	search_margin.add_theme_constant_override("margin_top", 0)
	search_margin.add_theme_constant_override("margin_bottom", 0)
	_search_panel.add_child(search_margin)

	var search_row := HBoxContainer.new()
	search_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	search_row.add_theme_constant_override("separation", 5)
	search_margin.add_child(search_row)

	_search_icon = TextureRect.new()
	_search_icon.texture = ICON_SEARCH
	_search_icon.custom_minimum_size = Vector2(16, 16)
	_search_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_search_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_search_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_search_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	search_row.add_child(_search_icon)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "搜索笔记"
	_search_edit.flat = true
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_search_edit.focus_mode = Control.FOCUS_ALL
	_search_edit.text_changed.connect(_on_search_changed)
	_search_edit.focus_entered.connect(_on_search_focus_changed.bind(true))
	_search_edit.focus_exited.connect(_on_search_focus_changed.bind(false))
	search_row.add_child(_search_edit)

	_search_clear_btn = _make_icon_button(ICON_CLOSE, "清空搜索", 32, 12)
	_search_clear_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_search_clear_btn.visible = false
	_search_clear_btn.pressed.connect(_on_search_clear_pressed)
	search_row.add_child(_search_clear_btn)

	_add_gap(side_vbox, 10)

	# --- 列表与空状态 ---
	_list_holder = Control.new()
	_list_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side_vbox.add_child(_list_holder)

	_list_scroll = ScrollContainer.new()
	_list_scroll.name = "NoteListScroll"
	_list_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_list_scroll.follow_focus = true
	_list_holder.add_child(_list_scroll)

	var list_pad := MarginContainer.new()
	list_pad.add_theme_constant_override("margin_left", 0)
	list_pad.add_theme_constant_override("margin_right", 3)
	list_pad.add_theme_constant_override("margin_top", 2)
	list_pad.add_theme_constant_override("margin_bottom", 6)
	list_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_scroll.add_child(list_pad)

	_note_list = VBoxContainer.new()
	_note_list.name = "NoteList"
	_note_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note_list.add_theme_constant_override("separation", 3)
	list_pad.add_child(_note_list)

	_list_empty = CenterContainer.new()
	_list_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_list_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list_holder.add_child(_list_empty)

	_empty_box = VBoxContainer.new()
	_empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_empty_box.add_theme_constant_override("separation", 8)
	_empty_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_list_empty.add_child(_empty_box)

	_empty_icon = TextureRect.new()
	_empty_icon.texture = ICON_ILLUSTRATION
	_empty_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_empty_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_empty_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_empty_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_box.add_child(_empty_icon)

	_empty_title = Label.new()
	_empty_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_box.add_child(_empty_title)

	_empty_caption = Label.new()
	_empty_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_box.add_child(_empty_caption)

	_add_gap(_empty_box, 6)

	_empty_btn = Button.new()
	_empty_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_empty_btn.focus_mode = Control.FOCUS_ALL
	_empty_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_empty_btn.pressed.connect(_on_empty_action_pressed)
	_empty_box.add_child(_empty_btn)

	_add_gap(side_vbox, 8)

	# --- 底部隐私说明 ---
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 5)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side_vbox.add_child(footer)

	_footer_icon = TextureRect.new()
	_footer_icon.texture = ICON_LOCK
	_footer_icon.custom_minimum_size = Vector2(12, 12)
	_footer_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_footer_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_footer_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_footer_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(_footer_icon)

	_footer_label = Label.new()
	_footer_label.text = "内容仅保存在本机"
	_footer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(_footer_label)


func _build_editor() -> void:
	_editor = PanelContainer.new()
	_editor.name = "Editor"
	_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_editor.mouse_filter = Control.MOUSE_FILTER_STOP
	_root_hbox.add_child(_editor)

	var editor_vbox := VBoxContainer.new()
	editor_vbox.add_theme_constant_override("separation", 0)
	_editor.add_child(editor_vbox)

	# --- 顶部状态栏 ---
	_topbar = MarginContainer.new()
	_topbar.add_theme_constant_override("margin_left", 32)
	_topbar.add_theme_constant_override("margin_right", 28)
	_topbar.add_theme_constant_override("margin_top", 12)
	_topbar.add_theme_constant_override("margin_bottom", 4)
	editor_vbox.add_child(_topbar)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	_topbar.add_child(top_row)

	_back_btn = _make_icon_button(ICON_BACK, "返回笔记列表", 40, 19)
	_back_btn.pressed.connect(_on_back_pressed)
	top_row.add_child(_back_btn)

	_status_box = HBoxContainer.new()
	_status_box.add_theme_constant_override("separation", 7)
	_status_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_status_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_box.gui_input.connect(_on_status_gui_input)
	top_row.add_child(_status_box)

	_status_dot = Panel.new()
	_status_dot.custom_minimum_size = Vector2(7, 7)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_box.add_child(_status_dot)

	_status_label = Label.new()
	_status_label.text = "已保存"
	_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_box.add_child(_status_label)

	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(top_spacer)

	_count_label = Label.new()
	_count_label.text = "0 字"
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(_count_label)

	_delete_btn = _make_icon_button(ICON_TRASH, "删除笔记", 40, 18)
	_delete_btn.pressed.connect(_on_delete_pressed)
	top_row.add_child(_delete_btn)

	# --- 编辑区 / 欢迎页 ---
	_editor_stage = Control.new()
	_editor_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_editor_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	editor_vbox.add_child(_editor_stage)

	_editor_margin = MarginContainer.new()
	_editor_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_editor_margin.add_theme_constant_override("margin_left", 36)
	_editor_margin.add_theme_constant_override("margin_right", 36)
	_editor_margin.add_theme_constant_override("margin_top", 12)
	_editor_margin.add_theme_constant_override("margin_bottom", 20)
	_editor_stage.add_child(_editor_margin)

	var content_vbox := VBoxContainer.new()
	content_vbox.add_theme_constant_override("separation", 0)
	_editor_margin.add_child(content_vbox)

	_title_edit = LineEdit.new()
	_title_edit.name = "TitleEdit"
	_title_edit.placeholder_text = "标题"
	_title_edit.flat = true
	_title_edit.focus_mode = Control.FOCUS_ALL
	_title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_edit.text_changed.connect(_on_title_changed)
	_title_edit.text_submitted.connect(_on_title_submitted)
	content_vbox.add_child(_title_edit)

	_add_gap(content_vbox, 2)

	_editor_rule = ColorRect.new()
	_editor_rule.custom_minimum_size.y = 1
	_editor_rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content_vbox.add_child(_editor_rule)

	_add_gap(content_vbox, 10)

	_body_edit = TextEdit.new()
	_body_edit.name = "BodyEdit"
	_body_edit.placeholder_text = "开始写点什么…"
	_body_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_body_edit.focus_mode = Control.FOCUS_ALL
	_body_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_edit.set_smooth_scroll_enabled(true)
	_body_edit.text_changed.connect(_on_body_changed)
	content_vbox.add_child(_body_edit)

	# 欢迎页（没有任何笔记时）
	_welcome = CenterContainer.new()
	_welcome.name = "Welcome"
	_welcome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_welcome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editor_stage.add_child(_welcome)

	_welcome_vbox = VBoxContainer.new()
	_welcome_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_welcome_vbox.add_theme_constant_override("separation", 0)
	_welcome_vbox.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_welcome.add_child(_welcome_vbox)

	_welcome_icon = TextureRect.new()
	_welcome_icon.texture = ICON_ILLUSTRATION
	_welcome_icon.custom_minimum_size = Vector2(210, 163)
	_welcome_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_welcome_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_welcome_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_welcome_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_welcome_vbox.add_child(_welcome_icon)

	_add_gap(_welcome_vbox, 14)

	_welcome_title = Label.new()
	_welcome_title.text = "把想法，留在一页纸上"
	_welcome_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_welcome_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_welcome_vbox.add_child(_welcome_title)

	_add_gap(_welcome_vbox, 8)

	_welcome_caption = Label.new()
	_welcome_caption.text = "无需登录，自动保存，只存在你的设备里"
	_welcome_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_welcome_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_welcome_vbox.add_child(_welcome_caption)

	_add_gap(_welcome_vbox, 22)

	_welcome_btn = Button.new()
	_welcome_btn.text = "写下第一条笔记"
	_welcome_btn.icon = ICON_PLUS
	_welcome_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_welcome_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_welcome_btn.focus_mode = Control.FOCUS_ALL
	_welcome_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_welcome_btn.pressed.connect(_on_new_pressed)
	_welcome_vbox.add_child(_welcome_btn)


func _make_icon_button(icon: Texture2D, tooltip: String, button_size: int, icon_size: int) -> Button:
	var button := Button.new()
	button.icon = icon
	button.tooltip_text = tooltip
	button.custom_minimum_size = Vector2(button_size, button_size)
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_constant_override("icon_max_width", icon_size)
	return button


func _add_gap(parent: Container, height: float) -> void:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(gap)


# ===========================================================================
# 主题与控件样式
# ===========================================================================

func _apply_theme() -> void:
	_palette = AppTheme.palette(_theme_mode)
	var p := _palette
	theme = AppTheme.make_theme(p, _fonts)

	# 基础背景
	_bg.color = p["bg"]
	_sidebar.add_theme_stylebox_override("panel", AppTheme.flat_box(p["sidebar"], 0))
	_divider.color = p["border"]
	_editor.add_theme_stylebox_override("panel", AppTheme.flat_box(p["bg"], 0))

	# 侧栏头部
	_logo_rect.modulate = p["accent"]
	_brand_label.add_theme_font_override("font", _fonts["serif_bold"])
	_brand_label.add_theme_font_size_override("font_size", 22)
	_brand_label.add_theme_color_override("font_color", p["text"])

	_theme_btn.icon = ICON_SUN if _theme_mode == "dark" else ICON_MOON
	_theme_btn.tooltip_text = "切换到浅色主题" if _theme_mode == "dark" else "切换到深色主题"
	_style_icon_button(_theme_btn, 18)

	_style_accent_button(_new_btn, 44, 15)
	_new_btn_icon.modulate = p["accent_on"]
	_new_btn_label.add_theme_font_override("font", _fonts["sans_semibold"])
	_new_btn_label.add_theme_font_size_override("font_size", 15)
	_new_btn_label.add_theme_color_override("font_color", p["accent_on"])

	# 搜索
	_style_search()

	# 侧栏底部
	_footer_icon.modulate = p["muted"]
	_footer_label.add_theme_font_override("font", _fonts["sans"])
	_footer_label.add_theme_font_size_override("font_size", 11)
	_footer_label.add_theme_color_override("font_color", p["muted"])

	# 编辑区顶栏
	_style_icon_button(_back_btn, 19)
	_style_icon_button(_delete_btn, 18, true)
	_count_label.add_theme_font_override("font", _fonts["sans"])
	_count_label.add_theme_font_size_override("font_size", 12)
	_count_label.add_theme_color_override("font_color", p["secondary"])
	_status_label.add_theme_font_override("font", _fonts["sans"])
	_status_label.add_theme_font_size_override("font_size", 12)
	_set_status(_save_state)

	# 标题与正文
	_title_edit.add_theme_font_override("font", _fonts["serif_bold"])
	_title_edit.add_theme_font_size_override("font_size", 30)
	for color_name in ["font_color", "font_selected_color", "font_uneditable_color"]:
		_title_edit.add_theme_color_override(color_name, p["text"])
	_title_edit.add_theme_color_override("font_placeholder_color", p["placeholder"])
	_title_edit.add_theme_color_override("caret_color", p["accent"])
	_title_edit.add_theme_color_override("selection_color", Color(p["accent"], 0.24))
	_title_edit.add_theme_constant_override("caret_width", 2)
	_title_edit.add_theme_constant_override("minimum_character_width", 1)
	var bare_line := AppTheme.empty_box(0.0, 0.0)
	_title_edit.add_theme_stylebox_override("normal", bare_line)
	_title_edit.add_theme_stylebox_override("focus", bare_line)
	_title_edit.add_theme_stylebox_override("read_only", bare_line)
	_editor_rule.color = p["hairline"]

	_body_edit.add_theme_font_override("font", _fonts["sans"])
	_body_edit.add_theme_font_size_override("font_size", 16)
	_body_edit.add_theme_color_override("font_color", p["text"])
	_body_edit.add_theme_color_override("font_placeholder_color", p["placeholder"])
	_body_edit.add_theme_color_override("font_selected_color", p["text"])
	_body_edit.add_theme_color_override("caret_color", p["accent"])
	_body_edit.add_theme_color_override("selection_color", Color(p["accent"], 0.24))
	_body_edit.add_theme_color_override("current_line_color", Color.TRANSPARENT)
	_body_edit.add_theme_color_override("background_color", Color.TRANSPARENT)
	_body_edit.add_theme_constant_override("line_spacing", 8)
	_body_edit.add_theme_constant_override("caret_width", 2)
	_body_edit.add_theme_stylebox_override("normal", _body_box())
	_body_edit.add_theme_stylebox_override("focus", _body_box())
	_body_edit.add_theme_stylebox_override("read_only", _body_box())

	# 欢迎页
	_welcome_icon.modulate = Color(p["accent"], 0.92)
	_welcome_title.add_theme_font_override("font", _fonts["serif_bold"])
	_welcome_title.add_theme_font_size_override("font_size", 26)
	_welcome_title.add_theme_color_override("font_color", p["text"])
	_welcome_caption.add_theme_font_override("font", _fonts["sans"])
	_welcome_caption.add_theme_font_size_override("font_size", 13)
	_welcome_caption.add_theme_color_override("font_color", p["secondary"])
	_style_accent_button(_welcome_btn, 44, 14)

	# 浮层
	_toast.apply_palette(p, _fonts)

	# 列表项与空状态跟随主题重建
	_rebuild_note_list(true)
	_update_editor_layout()
	_position_toast.call_deferred()


func _body_box() -> StyleBoxEmpty:
	var box := AppTheme.empty_box(0.0, 0.0)
	box.content_margin_right = 4.0
	box.content_margin_top = 2.0
	return box


func _style_accent_button(button: Button, height: int, font_size: int) -> void:
	var p := _palette
	var normal := AppTheme.flat_box(p["accent"], 12, Color.TRANSPARENT, 0, 16.0, 0.0)
	var hover := AppTheme.flat_box(p["accent_hover"], 12, Color.TRANSPARENT, 0, 16.0, 0.0)
	var pressed := AppTheme.flat_box(p["accent_pressed"], 12, Color.TRANSPARENT, 0, 16.0, 0.0)
	var disabled := AppTheme.flat_box(Color(p["accent"], 0.42), 12, Color.TRANSPARENT, 0, 16.0, 0.0)
	var focus := AppTheme.flat_box(Color.TRANSPARENT, 13, p["accent"], 2)
	focus.set_expand_margin_all(2.0)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_font_override("font", _fonts["sans_semibold"])
	button.add_theme_font_size_override("font_size", font_size)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(color_name, p["accent_on"])
	for color_name in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		button.add_theme_color_override(color_name, p["accent_on"])
	button.add_theme_color_override("font_disabled_color", Color(p["accent_on"], 0.7))
	button.add_theme_color_override("icon_disabled_color", Color(p["accent_on"], 0.7))
	button.add_theme_constant_override("h_separation", 7)
	button.add_theme_constant_override("icon_max_width", 18)
	button.custom_minimum_size.y = height
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _style_outline_button(button: Button, height: int, font_size: int) -> void:
	var p := _palette
	var normal := AppTheme.flat_box(Color.TRANSPARENT, 10, p["border"], 1, 15.0, 0.0)
	var hover := AppTheme.flat_box(p["hover"], 10, p["border"], 1, 15.0, 0.0)
	var pressed := AppTheme.flat_box(p["selected"], 10, p["border"], 1, 15.0, 0.0)
	var disabled := AppTheme.flat_box(Color.TRANSPARENT, 10, Color(p["border"], 0.5), 1, 15.0, 0.0)
	var focus := AppTheme.flat_box(Color.TRANSPARENT, 11, p["accent"], 2)
	focus.set_expand_margin_all(2.0)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_font_override("font", _fonts["sans_medium"])
	button.add_theme_font_size_override("font_size", font_size)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(color_name, p["text"])
	button.add_theme_color_override("font_disabled_color", p["muted"])
	button.add_theme_constant_override("h_separation", 6)
	button.add_theme_constant_override("icon_max_width", 16)
	button.custom_minimum_size.y = height
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _style_icon_button(button: Button, icon_size: int, danger: bool = false) -> void:
	var p := _palette
	var hover_bg: Color = p["danger_soft"] if danger else p["hover"]
	var pressed_bg: Color = Color(p["danger"], 0.16) if danger else p["selected"]
	var normal := AppTheme.flat_box(Color.TRANSPARENT, 10)
	var hover := AppTheme.flat_box(hover_bg, 10)
	var pressed := AppTheme.flat_box(pressed_bg, 10)
	var disabled := AppTheme.flat_box(Color.TRANSPARENT, 10)
	var focus := AppTheme.flat_box(Color.TRANSPARENT, 11, p["accent"], 2)
	focus.set_expand_margin_all(1.0)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_constant_override("icon_max_width", icon_size)
	button.add_theme_constant_override("h_separation", 0)
	button.add_theme_color_override("icon_normal_color", p["secondary"])
	button.add_theme_color_override("icon_hover_color", p["danger"] if danger else p["text"])
	button.add_theme_color_override("icon_pressed_color", p["danger"] if danger else p["text"])
	button.add_theme_color_override("icon_focus_color", p["danger"] if danger else p["text"])
	button.add_theme_color_override("icon_hover_pressed_color", p["danger"] if danger else p["text"])
	button.add_theme_color_override("icon_disabled_color", Color(p["muted"], 0.45))
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _style_search() -> void:
	var p := _palette
	_search_edit.add_theme_font_override("font", _fonts["sans"])
	_search_edit.add_theme_font_size_override("font_size", 14)
	for color_name in ["font_color", "font_selected_color", "font_uneditable_color"]:
		_search_edit.add_theme_color_override(color_name, p["text"])
	_search_edit.add_theme_color_override("font_placeholder_color", p["placeholder"])
	_search_edit.add_theme_color_override("caret_color", p["accent"])
	_search_edit.add_theme_color_override("selection_color", Color(p["accent"], 0.24))
	_search_edit.add_theme_constant_override("caret_width", 2)
	var bare_line := AppTheme.empty_box(0.0, 0.0)
	_search_edit.add_theme_stylebox_override("normal", bare_line)
	_search_edit.add_theme_stylebox_override("focus", bare_line)
	_search_edit.add_theme_stylebox_override("read_only", bare_line)
	_style_icon_button(_search_clear_btn, 12)
	_apply_search_panel_style()


func _apply_search_panel_style() -> void:
	if _search_panel == null:
		return
	var p := _palette
	var border_color: Color = p["accent"] if _search_focused else Color.TRANSPARENT
	_search_panel.add_theme_stylebox_override("panel", AppTheme.flat_box(p["input"], 11, border_color, 1))
	_search_icon.modulate = p["accent"] if _search_focused else p["muted"]


# ===========================================================================
# 列表、搜索与空状态
# ===========================================================================

func _normalized_query() -> String:
	return _search_query.strip_edges().to_lower()


func _note_matches(note: Dictionary, query: String) -> bool:
	if query.is_empty():
		return true
	var title := str(note.get("title", "")).to_lower()
	var content := str(note.get("content", "")).to_lower()
	return title.contains(query) or content.contains(query)


func _rebuild_note_list(keep_scroll: bool = true) -> void:
	if _note_list == null or _palette.is_empty():
		return
	var scroll_before := _list_scroll.scroll_vertical

	for child in _note_list.get_children():
		_note_list.remove_child(child)
		child.queue_free()

	var query := _normalized_query()
	var now := Time.get_unix_time_from_system()
	if _store != null:
		for note in _store.all_notes_ordered():
			if not _note_matches(note, query):
				continue
			var item = NoteItem.new()
			item.setup(
				note,
				str(note["id"]) == _current_id,
				_format_relative_time(float(note["updated_at"]), now),
				_make_preview(str(note["content"])),
				_palette,
				_fonts,
				_drag_active and str(note["id"]) == _drag_note_id
			)
			item.note_chosen.connect(_on_note_chosen)
			_note_list.add_child(item)

	_update_empty_state()
	if _list_scroll.visible:
		_list_scroll.set_deferred("scroll_vertical", scroll_before if keep_scroll else 0)


func _update_empty_state() -> void:
	if _list_empty == null or _palette.is_empty() or _store == null:
		return
	var p := _palette
	var has_items := _note_list.get_child_count() > 0
	_list_scroll.visible = has_items
	_list_empty.visible = not has_items
	if has_items:
		return

	_empty_mode = "search" if not _normalized_query().is_empty() else "notes"
	_empty_title.add_theme_font_override("font", _fonts["sans_semibold"])
	_empty_title.add_theme_font_size_override("font_size", 15)
	_empty_title.add_theme_color_override("font_color", p["text"])
	_empty_caption.add_theme_font_override("font", _fonts["sans"])
	_empty_caption.add_theme_font_size_override("font_size", 12)
	_empty_caption.add_theme_color_override("font_color", p["secondary"])

	if _empty_mode == "search":
		_empty_icon.texture = ICON_SEARCH
		_empty_icon.custom_minimum_size = Vector2(48, 48)
		_empty_icon.modulate = p["muted"]
		_empty_title.text = "没有找到相关笔记"
		_empty_caption.text = "换个关键词试试，或者清空搜索。"
		_empty_btn.text = "清空搜索"
		_style_outline_button(_empty_btn, 38, 13)
	else:
		_empty_icon.texture = ICON_ILLUSTRATION
		_empty_icon.custom_minimum_size = Vector2(148, 115)
		_empty_icon.modulate = Color(p["accent"], 0.9)
		_empty_title.text = "还没有笔记"
		_empty_caption.text = "写下第一句话，\n它会自动保存在这里。"
		_empty_btn.text = "写下第一条"
		_style_accent_button(_empty_btn, 40, 13)


func _make_preview(content: String) -> String:
	var flattened := content.replace("\r", " ").replace("\n", " ").replace("\t", " ")
	var pieces := flattened.split(" ", false)
	return " ".join(pieces)


func _format_relative_time(timestamp: float, now: float) -> String:
	if timestamp <= 0.0:
		return ""
	var diff := maxf(now - timestamp, 0.0)
	if diff < 60.0:
		return "刚刚"
	if diff < 3600.0:
		return "%d 分钟前" % int(diff / 60.0)

	var bias_seconds := 0
	var zone := Time.get_time_zone_from_system()
	if zone is Dictionary:
		bias_seconds = int(zone.get("bias", 0)) * 60
	var now_local := int(now) + bias_seconds
	var stamp_local := int(timestamp) + bias_seconds
	var day_diff := int(floor(float(now_local) / 86400.0)) - int(floor(float(stamp_local) / 86400.0))
	var stamp_dt := Time.get_datetime_dict_from_unix_time(stamp_local)
	if day_diff <= 0:
		return "今天 %02d:%02d" % [int(stamp_dt.get("hour", 0)), int(stamp_dt.get("minute", 0))]
	if day_diff == 1:
		return "昨天 %02d:%02d" % [int(stamp_dt.get("hour", 0)), int(stamp_dt.get("minute", 0))]
	var now_dt := Time.get_datetime_dict_from_unix_time(now_local)
	if int(stamp_dt.get("year", 0)) == int(now_dt.get("year", 0)):
		return "%d月%d日" % [int(stamp_dt.get("month", 1)), int(stamp_dt.get("day", 1))]
	return "%d年%d月%d日" % [int(stamp_dt.get("year", 0)), int(stamp_dt.get("month", 1)), int(stamp_dt.get("day", 1))]


func _on_search_changed(new_text: String) -> void:
	_cancel_list_gesture()
	_search_query = new_text
	_search_clear_btn.visible = not new_text.is_empty()
	_rebuild_note_list(false)


func _set_search_text(text: String) -> void:
	_cancel_list_gesture()
	_search_edit.set_block_signals(true)
	_search_edit.text = text
	_search_edit.set_block_signals(false)
	_search_query = text
	_search_clear_btn.visible = not text.is_empty()
	_rebuild_note_list(false)


func _on_search_focus_changed(focused: bool) -> void:
	_search_focused = focused
	_apply_search_panel_style()


func _on_search_panel_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			_search_edit.grab_focus()
			_search_edit.caret_column = _search_edit.text.length()


func _on_search_clear_pressed() -> void:
	_clear_search(not _is_narrow)


func _clear_search(focus_search: bool = true) -> void:
	_set_search_text("")
	if focus_search:
		_focus_search_field.call_deferred()
	else:
		_release_focus.call_deferred()


func _focus_search() -> void:
	if _is_narrow:
		_mobile_view = "list"
		_update_responsive(false)
	_focus_search_field.call_deferred()


func _focus_search_field() -> void:
	if not _search_edit.is_visible_in_tree():
		return
	_search_edit.grab_focus()
	_search_edit.caret_column = _search_edit.text.length()


func _release_focus() -> void:
	get_viewport().gui_release_focus()


# ===========================================================================
# 编辑器与自动保存
# ===========================================================================

func _load_current_into_editor() -> void:
	if _title_edit == null:
		return
	var note: Dictionary = _store.get_note(_current_id) if _current_id != "" else {}
	var has_note := not note.is_empty()

	_editor_margin.visible = has_note
	_topbar.visible = has_note
	_welcome.visible = not has_note

	_title_edit.set_block_signals(true)
	_body_edit.set_block_signals(true)
	if has_note:
		_title_edit.text = str(note.get("title", ""))
		_body_edit.text = str(note.get("content", ""))
	else:
		_title_edit.text = ""
		_body_edit.text = ""
	_title_edit.set_block_signals(false)
	_body_edit.set_block_signals(false)

	if has_note:
		_title_edit.caret_column = 0
		_body_edit.set_caret_line(0)
		_body_edit.set_caret_column(0)
		_body_edit.set_v_scroll(0)
	_update_count()
	_set_status(SaveState.SAVED)
	# 进入笔记时不自动把焦点放到标题或正文，避免手机端一进入就弹出输入法。
	_blur_editor_focus.call_deferred()


func _blur_editor_focus() -> void:
	if not is_inside_tree():
		return
	var owner := get_viewport().gui_get_focus_owner()
	if owner == _title_edit or owner == _body_edit or _is_narrow:
		_release_focus()


func _update_count() -> void:
	if _count_label == null:
		return
	var count := _count_visible_chars(_body_edit.text)
	_count_label.text = "%d 字" % count


func _count_visible_chars(text: String) -> int:
	var count := 0
	var length := text.length()
	for i in length:
		var code := text.unicode_at(i)
		if code <= 32 or code == 0x00A0 or code == 0x3000 or code == 0x200B or code == 0xFEFF:
			continue
		count += 1
	return count


func _on_title_changed(new_text: String) -> void:
	_apply_edit(new_text, _body_edit.text)


func _on_body_changed() -> void:
	_apply_edit(_title_edit.text, _body_edit.text)


func _apply_edit(title: String, content: String) -> void:
	if _current_id.is_empty() or not _store.has_note(_current_id):
		return
	if not _store.update_note(_current_id, title, content):
		return
	_update_count()
	_dirty = true
	_save_deadline_ms = Time.get_ticks_msec() + SAVE_DEBOUNCE_MS
	_set_status(SaveState.SAVING)


func _on_title_submitted(_new_text: String) -> void:
	_focus_body_end.call_deferred()


func _focus_body_end() -> void:
	if _current_id.is_empty() or not _editor.is_visible_in_tree() or not _body_edit.is_visible_in_tree():
		return
	_body_edit.grab_focus()
	var last_line := maxi(_body_edit.get_line_count() - 1, 0)
	_body_edit.set_caret_line(last_line)
	_body_edit.set_caret_column(_body_edit.get_line(last_line).length())


func _process(delta: float) -> void:
	if not _initialized:
		return
	if _dirty and not _drag_active and Time.get_ticks_msec() >= _save_deadline_ms:
		_flush_save(true)
	if OS.has_feature("android"):
		# 小部件点击由原生跳板 Activity 写入 pending 文件，这里轻量轮询，
		# 不依赖 Godot Android 插件是否加载成功。
		_widget_poll_elapsed += delta
		if _widget_poll_elapsed >= WIDGET_PENDING_POLL_SEC:
			_widget_poll_elapsed = 0.0
			_consume_widget_open_request()
	_update_list_gesture(delta)


## 把当前内存数据写入磁盘。refresh_list 为 true 时同步刷新侧栏列表。
func _flush_save(refresh_list: bool = true, force: bool = false) -> bool:
	if not _dirty and not force:
		return true
	if _store.save():
		_dirty = false
		_set_status(SaveState.SAVED)
		_sync_widget_snapshot()
		if refresh_list:
			_rebuild_note_list(false)
		return true
	_dirty = true
	_set_status(SaveState.ERROR)
	return false


## 立即保存并刷新状态（用于新建、切换、删除与撤销）。
func _persist_now() -> bool:
	if _store.save():
		_dirty = false
		_set_status(SaveState.SAVED)
		_sync_widget_snapshot()
		return true
	_dirty = true
	_set_status(SaveState.ERROR)
	return false


func _set_status(state: int) -> void:
	_save_state = state
	if _status_dot == null or _palette.is_empty():
		return
	var p := _palette
	match state:
		SaveState.SAVED:
			_status_dot.add_theme_stylebox_override("panel", AppTheme.dot_box(p["saved"], 7))
			_status_label.text = "已保存"
			_status_label.add_theme_color_override("font_color", p["secondary"])
			_status_box.mouse_default_cursor_shape = Control.CURSOR_ARROW
			_status_box.tooltip_text = ""
		SaveState.SAVING:
			_status_dot.add_theme_stylebox_override("panel", AppTheme.dot_box(p["accent"], 7))
			_status_label.text = "正在保存…"
			_status_label.add_theme_color_override("font_color", p["secondary"])
			_status_box.mouse_default_cursor_shape = Control.CURSOR_ARROW
			_status_box.tooltip_text = ""
		SaveState.ERROR:
			_status_dot.add_theme_stylebox_override("panel", AppTheme.dot_box(p["danger"], 7))
			_status_label.text = "保存失败 · 点击重试"
			_status_label.add_theme_color_override("font_color", p["danger"])
			_status_box.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			_status_box.tooltip_text = "再次尝试把笔记保存到本机"


func _on_status_gui_input(event: InputEvent) -> void:
	if _save_state != SaveState.ERROR:
		return
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			_flush_save(true, true)


func _on_force_save() -> void:
	if _store == null:
		return
	_flush_save(true, true)


# ===========================================================================
# 新建、选择、删除与撤销
# ===========================================================================

func _is_current_blank() -> bool:
	if _current_id.is_empty():
		return false
	var note: Dictionary = _store.get_note(_current_id)
	if note.is_empty():
		return false
	return str(note.get("title", "")).strip_edges().is_empty() and str(note.get("content", "")).strip_edges().is_empty()


func _on_new_pressed() -> void:
	if not _initialized:
		return
	_cancel_list_gesture()
	if not _search_query.is_empty():
		_set_search_text("")

	# 已经停在一条空白笔记上时，不再创建新的空白笔记。
	if _current_id != "" and _is_current_blank():
		_set_mobile_view("editor")
		_blur_editor_focus.call_deferred()
		return

	if _dirty:
		_flush_save(false)

	var note: Dictionary = _store.create_note()
	_current_id = str(note["id"])
	_store.last_opened_id = _current_id
	_dirty = true
	_load_current_into_editor()
	_persist_now()
	_rebuild_note_list(false)
	_set_mobile_view("editor")
	_blur_editor_focus.call_deferred()


func _on_note_chosen(id: String) -> void:
	if not _store.has_note(id):
		return
	if id == _current_id:
		_set_mobile_view("editor")
		_blur_editor_focus.call_deferred()
		return
	_open_note(id, true)


func _open_note(id: String, from_user: bool) -> void:
	_cancel_list_gesture()
	if not _store.has_note(id):
		return
	if _dirty:
		_flush_save(false)
	_current_id = id
	_store.last_opened_id = id
	_load_current_into_editor()
	_persist_now()
	_rebuild_note_list(true)
	if from_user:
		_set_mobile_view("editor")
		_blur_editor_focus.call_deferred()


func _on_delete_pressed() -> void:
	_cancel_list_gesture()
	if _current_id.is_empty() or not _store.has_note(_current_id):
		return
	if _dirty:
		_flush_save(false)

	var old_note: Dictionary = _store.get_note(_current_id)
	var display_title := _display_title(old_note)
	var snapshot: Dictionary = _store.delete_note(_current_id)
	if snapshot.is_empty():
		return
	_deleted_snapshot = snapshot

	# 删除后回到主页面：窄屏回到列表，宽屏编辑器显示欢迎/空状态，不自动跳到下一条笔记。
	_current_id = ""
	_store.last_opened_id = ""
	_load_current_into_editor()
	_persist_now()
	_rebuild_note_list(true)
	if _is_narrow:
		_mobile_view = "list"
		_update_responsive(false)
	_blur_editor_focus.call_deferred()

	var message := "已删除「%s」" % _shorten(display_title, 12)
	_show_undo_toast(message)


func _visible_note_ids() -> Array:
	var ids: Array = []
	var query := _normalized_query()
	for note in _store.all_notes_ordered():
		if _note_matches(note, query):
			ids.append(str(note["id"]))
	return ids


func _first_visible_note_id() -> String:
	var query := _normalized_query()
	for note in _store.all_notes_ordered():
		if _note_matches(note, query):
			return str(note["id"])
	return ""


func _display_title(note: Dictionary) -> String:
	var title := str(note.get("title", "")).strip_edges()
	return title if not title.is_empty() else "无标题笔记"


func _shorten(text: String, max_chars: int) -> String:
	if text.length() <= max_chars:
		return text
	return text.substr(0, max_chars) + "…"


func _on_undo_delete() -> void:
	_cancel_list_gesture()
	if _deleted_snapshot.is_empty():
		return
	var snapshot: Dictionary = _deleted_snapshot
	_deleted_snapshot = {}

	if _dirty:
		_flush_save(false)
	var note: Dictionary = snapshot["note"]
	var index: int = int(snapshot["index"])
	var order_index: int = int(snapshot.get("order_index", -1))
	if not _store.restore_note(note, index, order_index):
		return

	var restored_id := str(note["id"])
	# 撤销删除不强行进入编辑页：恢复原存储位置与手动顺序位置后留在列表并滚动到该笔记；
	# 若撤销前已经打开了其他笔记，则保持那条笔记不变。
	var had_open_note: bool = not _current_id.is_empty() and _store.has_note(_current_id)
	if not had_open_note:
		_current_id = ""
		_store.last_opened_id = ""
		_load_current_into_editor()
	_persist_now()
	_rebuild_note_list(true)
	if not had_open_note:
		if _is_narrow:
			_mobile_view = "list"
			_update_responsive(false)
		else:
			_set_mobile_view("list")
		_scroll_to_note.call_deferred(restored_id)
	elif _is_narrow and _mobile_view == "list":
		_scroll_to_note.call_deferred(restored_id)


func _scroll_to_note(id: String) -> void:
	await get_tree().process_frame
	if not is_inside_tree() or _note_list == null:
		return
	for child in _note_list.get_children():
		if child is PanelContainer and child.get("note_id") == id:
			_list_scroll.ensure_control_visible(child)
			return


func _on_toast_expired() -> void:
	_deleted_snapshot = {}


func _show_undo_toast(message: String) -> void:
	_toast.start_undo(message, _palette, _fonts)
	_position_toast.call_deferred()


func _show_notice_toast(message: String) -> void:
	_toast.start_notice(message, _palette, _fonts)
	_position_toast.call_deferred()


func _position_toast() -> void:
	if _toast == null or not _toast.visible:
		return
	_toast.reset_size()
	var bottom := (TOAST_BOTTOM_MARGIN_MOBILE if _is_narrow else TOAST_BOTTOM_MARGIN_DESKTOP) + float(_safe_insets()["bottom"])
	var x := roundf((size.x - _toast.size.x) * 0.5)
	var y := roundf(size.y - _toast.size.y - bottom)
	_toast.position = Vector2(x, y)


func _on_empty_action_pressed() -> void:
	if _empty_mode == "search":
		_clear_search(not _is_narrow)
	else:
		_on_new_pressed()


# ===========================================================================
# 主界面列表：点击选择、长按拖动排序、手动滚动
# ===========================================================================

func _handle_list_pointer_event(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.pressed:
			if mouse_event.button_index == MOUSE_BUTTON_LEFT:
				return _try_start_list_press(mouse_event.position)
			return _is_list_pointer_gesture_active()
		if mouse_event.button_index == MOUSE_BUTTON_LEFT:
			return _handle_list_pointer_release(mouse_event.position)
		return _is_list_pointer_gesture_active()
	if event is InputEventScreenTouch:
		var touch_event := event as InputEventScreenTouch
		if touch_event.pressed:
			return _try_start_list_press(touch_event.position)
		return _handle_list_pointer_release(touch_event.position)
	if event is InputEventMouseMotion:
		var motion_event := event as InputEventMouseMotion
		return _handle_list_pointer_move(motion_event.position)
	if event is InputEventScreenDrag:
		var drag_event := event as InputEventScreenDrag
		return _handle_list_pointer_move(drag_event.position)
	if _is_list_pointer_gesture_active() and (event is InputEventPanGesture or event is InputEventMagnifyGesture):
		get_viewport().set_input_as_handled()
		return true
	return false


func _is_list_pointer_gesture_active() -> bool:
	return _drag_active or _manual_scroll_active or not _press_note_id.is_empty()


## 按下笔记条目时先进入候选状态（不立即选中）；返回 true 表示事件已被我们接管。
func _try_start_list_press(pos: Vector2) -> bool:
	# 触摸在部分平台会同时产生 ScreenTouch 与模拟的 MouseButton，第二个按下事件直接吞掉。
	if _is_list_pointer_gesture_active():
		get_viewport().set_input_as_handled()
		return true
	if not _initialized or _store == null:
		return false
	var item := _find_note_item_at(pos)
	if item == null:
		return false
	var note_id := str(item.get("note_id"))
	if note_id.is_empty() or not _store.has_note(note_id):
		return false

	_press_note_id = note_id
	_press_origin = pos
	_press_elapsed = 0.0
	# 搜索过滤期间不开放拖动，避免打乱隐藏条目的相对位置；少于两条笔记也无需排序。
	_press_drag_allowed = _normalized_query().is_empty() and _store.note_count() >= 2
	_gesture_last_pointer = pos
	# 按住笔记期间由我们接管手势（点击 / 长按拖动 / 手动滚动列表）。
	get_viewport().set_input_as_handled()
	return true


func _handle_list_pointer_move(pos: Vector2) -> bool:
	if not _is_list_pointer_gesture_active():
		return false
	# 同一次移动可能同时产生 ScreenDrag 和模拟的 MouseMotion，位置相同则只处理一次。
	if pos.is_equal_approx(_gesture_last_pointer):
		get_viewport().set_input_as_handled()
		return true
	var previous := _gesture_last_pointer
	_gesture_last_pointer = pos

	if _drag_active:
		_drag_pointer = pos
		_update_list_drag_target()
	elif _manual_scroll_active:
		_apply_manual_scroll(pos.y - previous.y)
	elif not _press_note_id.is_empty():
		if pos.distance_to(_press_origin) > LIST_DRAG_SLOP:
			# 移动超过阈值：取消长按与点击，改为拖动滚动列表（松手后不会误触进入笔记）。
			_clear_list_press()
			_manual_scroll_active = true
			_manual_scroll_remainder = 0.0
			if _list_scroll != null:
				_gesture_last_pointer = pos
				_apply_manual_scroll(pos.y - previous.y)
	get_viewport().set_input_as_handled()
	return true


func _handle_list_pointer_release(pos: Vector2) -> bool:
	if _drag_active:
		_drag_pointer = pos
		_update_list_drag_target()
		_finish_list_drag(true)
		get_viewport().set_input_as_handled()
		return true

	if _manual_scroll_active:
		_manual_scroll_active = false
		_manual_scroll_remainder = 0.0
		get_viewport().set_input_as_handled()
		return true

	if not _press_note_id.is_empty():
		var note_id := _press_note_id
		var moved := pos.distance_to(_press_origin) > LIST_DRAG_SLOP
		_clear_list_press()
		get_viewport().set_input_as_handled()
		if moved:
			return true
		var item := _find_note_item_at(pos)
		if item != null and str(item.get("note_id")) == note_id:
			_on_note_chosen(note_id)
		return true
	return false


func _process_list_press(delta: float) -> void:
	if _press_note_id.is_empty() or _drag_active:
		return
	_press_elapsed += delta
	if _press_drag_allowed and _press_elapsed >= LIST_LONG_PRESS_SEC:
		var note_id := _press_note_id
		var pointer := _gesture_last_pointer
		_clear_list_press()
		_begin_list_drag(note_id, pointer)


func _update_list_gesture(delta: float) -> void:
	_process_list_press(delta)
	if _drag_active:
		_drag_auto_scroll(delta)


func _clear_list_press() -> void:
	_press_note_id = ""
	_press_elapsed = 0.0
	_press_drag_allowed = false


func _find_note_item_at(pos: Vector2) -> Control:
	if _note_list == null or _list_scroll == null or _store == null:
		return null
	if not _sidebar.is_visible_in_tree() or not _list_scroll.is_visible_in_tree():
		return null
	if _toast != null and _toast.visible and _toast.get_global_rect().has_point(pos):
		return null
	if not _list_scroll.get_global_rect().has_point(pos):
		return null
	var bar := _list_scroll.get_v_scroll_bar()
	if bar != null and bar.visible and bar.get_global_rect().has_point(pos):
		return null
	for child in _note_list.get_children():
		if child is Control and child.visible and child.get_global_rect().has_point(pos):
			return child
	return null


func _apply_manual_scroll(delta_y: float) -> void:
	if _list_scroll == null:
		return
	var bar := _list_scroll.get_v_scroll_bar()
	if bar == null:
		return
	_manual_scroll_remainder += delta_y
	var step := int(_manual_scroll_remainder)
	if step == 0:
		return
	_manual_scroll_remainder -= float(step)
	var max_scroll := int(maxf(bar.max_value - bar.page, 0.0))
	_list_scroll.scroll_vertical = clampi(_list_scroll.scroll_vertical - step, 0, max_scroll)


func _begin_list_drag(note_id: String, pointer: Vector2) -> void:
	if _drag_active or _store == null or not _store.has_note(note_id):
		return
	if _dirty:
		# 先把未落盘的编辑内容保存，避免拖动过程中触发自动保存重建列表。
		_flush_save(false)
	_drag_active = true
	_drag_note_id = note_id
	_drag_pointer = pointer
	_gesture_last_pointer = pointer
	_drag_original_order = _store.get_order_ids()
	_drag_changed = false
	_rebuild_note_list(true)


func _update_list_drag_target() -> void:
	if not _drag_active or _store == null or _note_list == null:
		return
	var target := 0
	for child in _note_list.get_children():
		if not (child is Control) or not child.visible:
			continue
		if str(child.get("note_id")) == _drag_note_id:
			continue
		var rect: Rect2 = child.get_global_rect()
		if _drag_pointer.y > rect.position.y + rect.size.y * 0.5:
			target += 1
	var current: int = int(_store.get_order_ids().find(_drag_note_id))
	if current == -1 or target == current:
		return
	if _store.move_note(_drag_note_id, target):
		_drag_changed = true
		_rebuild_note_list(true)


func _drag_auto_scroll(delta: float) -> void:
	if _list_scroll == null or not _list_scroll.is_visible_in_tree():
		return
	var view := _list_scroll.get_global_rect()
	if view.size.y <= 1.0:
		return
	var pointer := _drag_pointer
	if pointer.x < view.position.x - 60.0 or pointer.x > view.end.x + 60.0:
		return
	var top_zone := view.position.y + LIST_DRAG_SCROLL_EDGE
	var bottom_zone := view.end.y - LIST_DRAG_SCROLL_EDGE
	var speed := 0.0
	if pointer.y < top_zone and pointer.y > view.position.y - LIST_DRAG_SCROLL_EDGE:
		var strength := clampf((top_zone - pointer.y) / LIST_DRAG_SCROLL_EDGE, 0.0, 1.0)
		speed = -maxf(120.0, LIST_DRAG_SCROLL_MAX_SPEED * strength)
	elif pointer.y > bottom_zone and pointer.y < view.end.y + LIST_DRAG_SCROLL_EDGE:
		var strength := clampf((pointer.y - bottom_zone) / LIST_DRAG_SCROLL_EDGE, 0.0, 1.0)
		speed = maxf(120.0, LIST_DRAG_SCROLL_MAX_SPEED * strength)
	if is_zero_approx(speed):
		return
	var bar := _list_scroll.get_v_scroll_bar()
	if bar == null:
		return
	var max_scroll := int(maxf(bar.max_value - bar.page, 0.0))
	if max_scroll <= 0:
		return
	var current := _list_scroll.scroll_vertical
	var next := clampi(int(roundf(float(current) + speed * delta)), 0, max_scroll)
	if next != current:
		_list_scroll.scroll_vertical = next
		_update_list_drag_target()


func _finish_list_drag(commit: bool) -> void:
	if not _drag_active:
		return
	var changed := _drag_changed
	var original: Array = _drag_original_order
	_drag_active = false
	_drag_note_id = ""
	_drag_pointer = Vector2.ZERO
	_drag_original_order = []
	_drag_changed = false
	if not commit and changed:
		_store.apply_order(original)
		_rebuild_note_list(true)
		return
	if commit and changed:
		_persist_now()
	_rebuild_note_list(true)


## 取消尚未完成的按下、滚动或拖动。拖动中取消会恢复原来的顺序；不写入磁盘。
func _cancel_list_gesture() -> void:
	_clear_list_press()
	_manual_scroll_active = false
	_manual_scroll_remainder = 0.0
	if _drag_active:
		_finish_list_drag(false)


# ===========================================================================
# 响应式布局与窗口事件
# ===========================================================================

func _on_root_resized() -> void:
	if not _initialized:
		return
	_cancel_list_gesture()
	_update_responsive(false)
	_update_editor_layout()
	_position_toast.call_deferred()


func _set_mobile_view(view: String) -> void:
	_mobile_view = view
	if _is_narrow:
		_update_responsive(false)


func _update_responsive(initial: bool) -> void:
	if _root_hbox == null:
		return
	var narrow := size.x < MOBILE_BREAKPOINT
	if not _responsive_ready:
		_responsive_ready = true
		if initial:
			_mobile_view = "list"
	elif narrow and not _is_narrow and not _current_id.is_empty():
		# 从宽屏缩窄时保留正在编辑的笔记，而不是把用户丢回列表。
		_mobile_view = "editor"
	_is_narrow = narrow

	if narrow and _mobile_view == "editor" and _current_id.is_empty():
		_mobile_view = "list"

	if narrow:
		_sidebar.visible = _mobile_view == "list"
		_divider.visible = false
		_editor.visible = _mobile_view == "editor"
		_sidebar.custom_minimum_size.x = 0
		_sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_back_btn.visible = true
	else:
		_sidebar.visible = true
		_divider.visible = true
		_editor.visible = true
		_sidebar.custom_minimum_size.x = SIDEBAR_WIDTH
		_sidebar.size_flags_horizontal = Control.SIZE_FILL
		_back_btn.visible = false

	_update_editor_layout()
	_position_toast.call_deferred()


func _update_editor_layout() -> void:
	if _editor_margin == null or _palette.is_empty():
		return
	var editor_width := _editor.size.x
	if editor_width <= 1.0:
		editor_width = size.x if _is_narrow else maxf(size.x - SIDEBAR_WIDTH - 1.0, 320.0)

	# 移动端为刘海、挖孔与手势条留出安全边距（桌面端恒为 0）。
	var safe := _safe_insets()
	var safe_left := int(ceil(float(safe["left"])))
	var safe_right := int(ceil(float(safe["right"])))
	var safe_top := int(ceil(float(safe["top"])))
	var safe_bottom := int(ceil(float(safe["bottom"])))
	_side_margin.add_theme_constant_override("margin_left", 16 + safe_left)
	_side_margin.add_theme_constant_override("margin_right", 16 + safe_right)
	_side_margin.add_theme_constant_override("margin_top", 18 + safe_top)
	_side_margin.add_theme_constant_override("margin_bottom", 12 + safe_bottom)

	var side: int
	if _is_narrow:
		side = 18 if editor_width < 380.0 else 28
		_editor_margin.add_theme_constant_override("margin_top", 10 + safe_top)
		_editor_margin.add_theme_constant_override("margin_bottom", 14 + safe_bottom)
		_topbar.add_theme_constant_override("margin_left", 8 + safe_left)
		_topbar.add_theme_constant_override("margin_right", 6 + safe_right)
		_topbar.add_theme_constant_override("margin_top", 8 + safe_top)
		_topbar.add_theme_constant_override("margin_bottom", 2)
		_title_edit.add_theme_font_size_override("font_size", 26 if editor_width < 380.0 else 28)
		_welcome_icon.custom_minimum_size = Vector2(166, 129)
		_welcome_title.add_theme_font_size_override("font_size", 22)
		_welcome_caption.add_theme_font_size_override("font_size", 12)
	else:
		side = int(clampf((editor_width - CONTENT_MAX_WIDTH) * 0.5, 34.0, 200.0))
		_editor_margin.add_theme_constant_override("margin_top", 12 + safe_top)
		_editor_margin.add_theme_constant_override("margin_bottom", 20 + safe_bottom)
		_topbar.add_theme_constant_override("margin_left", side)
		_topbar.add_theme_constant_override("margin_right", maxi(side - 4, 8) + safe_right)
		_topbar.add_theme_constant_override("margin_top", 12 + safe_top)
		_topbar.add_theme_constant_override("margin_bottom", 4)
		_title_edit.add_theme_font_size_override("font_size", 30)
		_welcome_icon.custom_minimum_size = Vector2(204, 159)
		_welcome_title.add_theme_font_size_override("font_size", 26)
		_welcome_caption.add_theme_font_size_override("font_size", 13)

	_editor_margin.add_theme_constant_override("margin_left", side + safe_left)
	_editor_margin.add_theme_constant_override("margin_right", side + safe_right)


## 以逻辑像素返回屏幕安全区相对窗口的四边内缩量；非移动端或无法判断时全部为 0。
func _safe_insets() -> Dictionary:
	var insets := {"top": 0.0, "bottom": 0.0, "left": 0.0, "right": 0.0}
	if not OS.has_feature("mobile"):
		return insets
	if not is_inside_tree() or size.x <= 0.0 or size.y <= 0.0:
		return insets
	var win_size := DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		return insets
	var safe := DisplayServer.get_display_safe_area()
	var win_rect := Rect2i(DisplayServer.window_get_position(), win_size)
	if safe.size.x <= 0 or safe.size.y <= 0 or not safe.intersects(win_rect):
		return insets
	var scale_x := size.x / float(win_size.x)
	var scale_y := size.y / float(win_size.y)
	insets["left"] = clampf(float(safe.position.x - win_rect.position.x), 0.0, float(win_size.x)) * scale_x
	insets["top"] = clampf(float(safe.position.y - win_rect.position.y), 0.0, float(win_size.y)) * scale_y
	insets["right"] = clampf(float(win_rect.end.x - safe.end.x), 0.0, float(win_size.x)) * scale_x
	insets["bottom"] = clampf(float(win_rect.end.y - safe.end.y), 0.0, float(win_size.y)) * scale_y
	return insets


func _on_back_pressed() -> void:
	if _is_list_pointer_gesture_active():
		_cancel_list_gesture()
		return
	if _is_narrow and _mobile_view == "editor":
		_mobile_view = "list"
		_update_responsive(false)
		_release_focus.call_deferred()


func _toggle_theme() -> void:
	_cancel_list_gesture()
	_theme_mode = "dark" if _theme_mode == "light" else "light"
	_save_theme_setting()
	_apply_theme()
	_sync_widget_snapshot()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_quit()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if not _initialized:
			return
		if _is_list_pointer_gesture_active():
			_cancel_list_gesture()
		elif _is_narrow and _mobile_view == "editor":
			_on_back_pressed()
		else:
			_request_quit()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		if _initialized:
			_cancel_list_gesture()
			if _dirty:
				_flush_save(true)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		if _initialized and OS.has_feature("android"):
			_schedule_widget_open_check()


func _request_quit() -> void:
	if not _initialized:
		get_tree().quit()
		return
	_cancel_list_gesture()
	if _dirty and not _flush_save(true):
		# 保存失败时留在应用内，让用户看到错误提示并重试。
		return
	get_tree().quit()


# ===========================================================================
# 快捷键与设置
# ===========================================================================

func _input(event: InputEvent) -> void:
	if _handle_list_pointer_event(event):
		return
	if not _initialized:
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if _drag_active or not _press_note_id.is_empty() or _manual_scroll_active:
		if key.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_cancel_list_gesture()
			return
		_cancel_list_gesture()
	var command := key.ctrl_pressed or key.meta_pressed

	if command and key.keycode == KEY_N:
		get_viewport().set_input_as_handled()
		_on_new_pressed()
	elif command and key.keycode == KEY_F:
		get_viewport().set_input_as_handled()
		_focus_search()
	elif command and key.keycode == KEY_S:
		get_viewport().set_input_as_handled()
		_on_force_save()
	elif key.keycode == KEY_ESCAPE:
		if _search_edit.has_focus() and not _search_query.is_empty():
			get_viewport().set_input_as_handled()
			_clear_search(true)
		elif _search_edit.has_focus():
			get_viewport().set_input_as_handled()
			if not _is_narrow and not _current_id.is_empty():
				_focus_body_end.call_deferred()
			else:
				_release_focus.call_deferred()
		elif _is_narrow and _mobile_view == "editor":
			get_viewport().set_input_as_handled()
			_on_back_pressed()


func _load_theme_setting() -> String:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return "light"
	var mode := str(config.get_value("appearance", "theme", "light"))
	return "dark" if mode == "dark" else "light"


func _save_theme_setting() -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value("appearance", "theme", _theme_mode)
	config.save(SETTINGS_PATH)


func _window() -> Window:
	if not is_inside_tree():
		return null
	return get_window()


# ===========================================================================
# Android 桌面小部件
# ===========================================================================

## Android 上由 YiyeWidget 原生插件提供；桌面端或插件缺失时返回 null。
## 注意：Android 插件单例是 JNISingleton，has_method() 对 @UsedByGodot 方法始终返回
## false，所以这里不能做 has_method() 检查，只能确认单例存在后直接调用。
func _resolve_widget_plugin():
	if not OS.has_feature("android"):
		return null
	if not Engine.has_singleton(WIDGET_PLUGIN_NAME):
		return null
	var plugin = Engine.get_singleton(WIDGET_PLUGIN_NAME)
	if plugin == null:
		return null
	return plugin


## 把主题与主界面最上面的 5 条笔记推送给桌面小部件（兜底快照与刷新触发）。失败不应影响应用本身的保存流程。
func _sync_widget_snapshot() -> void:
	if _widget_plugin == null or _store == null:
		return
	var notes: Array = []
	for note in _store.all_notes_ordered():
		if notes.size() >= WIDGET_NOTE_LIMIT:
			break
		notes.append({
			"id": str(note["id"]),
			"title": _display_title(note),
			"preview": _make_widget_preview(str(note.get("content", ""))),
			"updatedAt": float(note.get("updated_at", 0.0)),
		})
	var payload := {
		"theme": _theme_mode,
		"notes": notes,
	}
	_widget_plugin.syncWidget(JSON.stringify(payload))


func _make_widget_preview(content: String, max_chars: int = WIDGET_PREVIEW_CHARS) -> String:
	var flattened := _make_preview(content)
	if flattened.length() <= max_chars:
		return flattened
	return flattened.substr(0, max_chars) + "…"


## 读取并删除点击小部件条目时由原生跳板写入的待打开笔记 id。
func _take_widget_pending_note_id() -> String:
	if not FileAccess.file_exists(WIDGET_PENDING_FILE):
		return ""
	var file := FileAccess.open(WIDGET_PENDING_FILE, FileAccess.READ)
	if file == null:
		return ""
	var note_id := file.get_as_text().strip_edges()
	file.close()
	var dir := DirAccess.open("user://")
	if dir != null:
		dir.remove(WIDGET_PENDING_FILE.get_file())
	return note_id


## 检查是否有来自小部件点击的待打开笔记；有则定位并切换到编辑页。
func _consume_widget_open_request() -> void:
	if not _initialized or _store == null or not OS.has_feature("android"):
		return
	var note_id := _take_widget_pending_note_id()
	if note_id.is_empty() or not _store.has_note(note_id):
		return
	_cancel_list_gesture()
	if not _search_query.is_empty():
		_set_search_text("")
	if note_id == _current_id:
		_set_mobile_view("editor")
		_blur_editor_focus.call_deferred()
		return
	if _dirty:
		_flush_save(false)
	_current_id = note_id
	_store.last_opened_id = note_id
	_load_current_into_editor()
	_persist_now()
	_rebuild_note_list(true)
	_set_mobile_view("editor")
	_blur_editor_focus.call_deferred()


func _schedule_widget_open_check() -> void:
	if _widget_open_check_queued:
		return
	_widget_open_check_queued = true
	_run_widget_open_check.call_deferred()


func _run_widget_open_check() -> void:
	_widget_open_check_queued = false
	if not is_inside_tree() or not _initialized:
		return
	_consume_widget_open_request()
	_sync_widget_snapshot()


func _report_startup_messages(loaded: bool) -> void:
	if not loaded:
		_show_notice_toast("笔记文件读取失败，原文件已另存")
	elif _store.recovered_from_backup:
		_show_notice_toast("已从备份恢复笔记数据")
