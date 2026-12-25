extends RefCounted
## 笔记数据与本地持久化。
##
## 数据保存在 user://notes.json：
##   - 写入时先写 .tmp 并校验，再把旧主文件轮换为 .bak，最后替换主文件；
##   - 主文件损坏或丢失时尝试从 .bak 恢复；
##   - 损坏的原文件会另存为 *.corrupt-<时间戳>，不会被静默覆盖。

const SCHEMA_VERSION := 1
const DEFAULT_PATH := "user://notes.json"

var data_path: String = DEFAULT_PATH
var notes: Array = []
## 手动排列的显示顺序（笔记 id 列表）；新的笔记放在最前，拖动后顺序持久保存。
var order_ids: Array = []
var last_opened_id: String = ""

var last_error: String = ""
var recovered_from_backup: bool = false
var load_failed: bool = false
var corrupt_file_backup: String = ""

# 主文件当前是否可信；不可信时保存不会把旧主文件轮换成备份。
var _main_trusted: bool = true


func _init(path: String = DEFAULT_PATH) -> void:
	data_path = path


# ---------------------------------------------------------------------------
# 读取
# ---------------------------------------------------------------------------

## 读取本地数据。没有数据文件时返回 true 并保持空数据。
## 主文件损坏但备份可用时返回 true，同时 recovered_from_backup 为 true。
## 主文件与备份都不可用时返回 false，原文件仍会被保留副本。
func load_notes() -> bool:
	notes = []
	order_ids = []
	last_opened_id = ""
	last_error = ""
	recovered_from_backup = false
	load_failed = false
	corrupt_file_backup = ""
	_main_trusted = true

	var backup_path := _backup_path()
	var main_exists := FileAccess.file_exists(data_path)
	var backup_exists := FileAccess.file_exists(backup_path)

	if not main_exists and not backup_exists:
		return true

	if main_exists:
		var main_payload := _read_payload(data_path)
		if not main_payload.is_empty():
			_apply_payload(main_payload)
			_main_trusted = true
			return true

	if backup_exists:
		var backup_payload := _read_payload(backup_path)
		if not backup_payload.is_empty():
			if main_exists:
				corrupt_file_backup = _preserve_corrupt_file(data_path)
			_apply_payload(backup_payload)
			recovered_from_backup = true
			_main_trusted = false
			if not _repair_main_from_current():
				last_error = "已从备份恢复数据，但写回主文件失败。"
			return true

	# 主文件和备份都无法使用：保留副本，避免后续保存时静默覆盖现场。
	load_failed = true
	_main_trusted = false
	if main_exists:
		corrupt_file_backup = _preserve_corrupt_file(data_path)
	elif backup_exists:
		corrupt_file_backup = _preserve_corrupt_file(backup_path)
	last_error = "无法读取笔记文件，原文件已另存备份。"
	return false


# ---------------------------------------------------------------------------
# 笔记操作（只改内存，不立即落盘）
# ---------------------------------------------------------------------------

func create_note(title: String = "", content: String = "") -> Dictionary:
	var now := Time.get_unix_time_from_system()
	var note := {
		"id": _generate_id(),
		"title": title,
		"content": content,
		"created_at": now,
		"updated_at": now,
	}
	notes.push_front(note)
	order_ids.push_front(note["id"])
	return note.duplicate(true)


func get_note(id: String) -> Dictionary:
	var index := _index_of(id)
	if index == -1:
		return {}
	return notes[index].duplicate(true)


func update_note(id: String, title: String, content: String, updated_at: float = -1.0) -> bool:
	var index := _index_of(id)
	if index == -1:
		return false
	var note: Dictionary = notes[index]
	note["title"] = title
	note["content"] = content
	note["updated_at"] = updated_at if updated_at >= 0.0 else Time.get_unix_time_from_system()
	return true


## 删除并返回 {"note": Dictionary, "index": int, "order_index": int}，找不到时返回空字典。
## index 是底层存储下标（用于精确恢复存储位置），order_index 是手动显示顺序中的位置。
func delete_note(id: String) -> Dictionary:
	var index := _index_of(id)
	if index == -1:
		return {}
	var order_index := order_ids.find(id)
	var removed: Dictionary = notes[index]
	notes.remove_at(index)
	if order_index != -1:
		order_ids.remove_at(order_index)
	return {
		"note": removed.duplicate(true),
		"index": index,
		"order_index": order_index,
	}


## 恢复被删除的笔记（撤销删除）。相同 id 已存在时拒绝恢复。
## order_index 为原显示位置；-1 表示追加到显示顺序末尾。
func restore_note(note: Dictionary, index: int = -1, order_index: int = -1) -> bool:
	var normalized := _normalize_note(note)
	if normalized.is_empty() or _index_of(normalized["id"]) != -1:
		return false
	if index < 0 or index > notes.size():
		notes.append(normalized)
	else:
		notes.insert(index, normalized)
	var restored_id: String = normalized["id"]
	if order_index >= 0 and order_index <= order_ids.size():
		order_ids.insert(order_index, restored_id)
	else:
		order_ids.append(restored_id)
	_reconcile_order()
	return true


func has_note(id: String) -> bool:
	return _index_of(id) != -1


## 返回按最近更新时间倒序排列的副本，不改变内部存储顺序。
func all_notes_sorted() -> Array:
	var copy: Array = []
	for note in notes:
		copy.append(note.duplicate(true))
	copy.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["updated_at"] != b["updated_at"]:
			return a["updated_at"] > b["updated_at"]
		if a["created_at"] != b["created_at"]:
			return a["created_at"] > b["created_at"]
		return str(a["id"]) < str(b["id"])
	)
	return copy


func note_count() -> int:
	return notes.size()


# ---------------------------------------------------------------------------
# 手动排序
# ---------------------------------------------------------------------------

## 按手动排列顺序返回副本（主界面列表与小部件都使用这个顺序）。
func all_notes_ordered() -> Array:
	if order_ids.size() != notes.size():
		_reconcile_order()
	var by_id: Dictionary = {}
	for note in notes:
		by_id[str(note["id"])] = note
	var ordered: Array = []
	for id in order_ids:
		if by_id.has(id):
			ordered.append(by_id[id].duplicate(true))
	return ordered


## 当前手动顺序的笔记 id 副本。
func get_order_ids() -> Array:
	if order_ids.size() != notes.size():
		_reconcile_order()
	return order_ids.duplicate()


## 把指定笔记移动到新的显示位置（0 为最上面），超出范围会被限制到首尾。
func move_note(id: String, new_index: int) -> bool:
	var from := order_ids.find(id)
	if from == -1:
		return false
	if order_ids.size() != notes.size():
		_reconcile_order()
		from = order_ids.find(id)
		if from == -1:
			return false
	var to := clampi(new_index, 0, order_ids.size() - 1)
	if from == to:
		return true
	order_ids.remove_at(from)
	order_ids.insert(to, id)
	return true


## 用一组 id 整体替换手动顺序（用于取消拖动时恢复原顺序）；必须恰好是当前全部笔记。
func apply_order(ids: Array) -> bool:
	if ids.size() != order_ids.size() or ids.size() != notes.size():
		return false
	var known: Dictionary = {}
	for note in notes:
		known[str(note["id"])] = true
	var next_order: Array = []
	var seen: Dictionary = {}
	for raw in ids:
		if not (raw is String):
			return false
		var id: String = raw
		if not known.has(id) or seen.has(id):
			return false
		seen[id] = true
		next_order.append(id)
	if next_order.size() != known.size():
		return false
	order_ids = next_order
	return true


## 保证 order_ids 恰好包含所有现存笔记一次；缺失的条目按更新时间倒序追加。
func _reconcile_order() -> void:
	var by_id: Dictionary = {}
	for note in notes:
		by_id[str(note["id"])] = note
	var cleaned: Array = []
	var seen: Dictionary = {}
	for raw in order_ids:
		if raw is String and by_id.has(raw) and not seen.has(raw):
			cleaned.append(raw)
			seen[raw] = true
	if cleaned.size() < notes.size():
		var remaining: Array = []
		for note in notes:
			if not seen.has(str(note["id"])):
				remaining.append(note)
		remaining.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a["updated_at"] != b["updated_at"]:
				return a["updated_at"] > b["updated_at"]
			if a["created_at"] != b["created_at"]:
				return a["created_at"] > b["created_at"]
			return str(a["id"]) < str(b["id"])
		)
		for note in remaining:
			cleaned.append(str(note["id"]))
	order_ids = cleaned


# ---------------------------------------------------------------------------
# 写入
# ---------------------------------------------------------------------------

## 保存到磁盘。先写并校验临时文件，再轮换备份与主文件。
func save() -> bool:
	var temp_path := _write_temp_file()
	if temp_path.is_empty():
		return false

	var main_path := _abs(data_path)
	var backup_path := _abs(_backup_path())

	if FileAccess.file_exists(main_path) and _main_trusted:
		if FileAccess.file_exists(backup_path):
			var remove_error := DirAccess.remove_absolute(backup_path)
			if remove_error != OK and FileAccess.file_exists(backup_path):
				last_error = "无法更新旧备份（错误码 %d）。" % remove_error
				_remove_if_exists(temp_path)
				return false

		var rotate_error := DirAccess.rename_absolute(main_path, backup_path)
		if rotate_error != OK:
			last_error = "无法备份现有笔记文件（错误码 %d）。" % rotate_error
			_remove_if_exists(temp_path)
			return false

		var replace_error := DirAccess.rename_absolute(temp_path, main_path)
		if replace_error != OK:
			# 尽量把旧主文件还原，避免主文件暂时缺席。
			DirAccess.rename_absolute(backup_path, main_path)
			last_error = "无法写入笔记文件（错误码 %d）。" % replace_error
			_remove_if_exists(temp_path)
			return false
	else:
		# 没有可信的旧主文件（首次保存、或旧文件已损坏并另存过）。
		if FileAccess.file_exists(main_path):
			var remove_main_error := DirAccess.remove_absolute(main_path)
			if remove_main_error != OK:
				last_error = "无法替换损坏的笔记文件（错误码 %d）。" % remove_main_error
				_remove_if_exists(temp_path)
				return false
		var rename_error := DirAccess.rename_absolute(temp_path, main_path)
		if rename_error != OK:
			last_error = "无法写入笔记文件（错误码 %d）。" % rename_error
			_remove_if_exists(temp_path)
			return false

	_main_trusted = true
	last_error = ""
	return true


func _write_temp_file() -> String:
	_reconcile_order()
	var main_path := _abs(data_path)
	var directory := main_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK:
			last_error = "无法创建数据目录（错误码 %d）。" % mkdir_error
			return ""

	var payload := {
		"version": SCHEMA_VERSION,
		"last_opened_id": last_opened_id if _index_of(last_opened_id) != -1 else "",
		"notes": notes,
		"order": order_ids,
	}
	var json_text := JSON.stringify(payload, "\t", false, true)
	var temp_path := main_path + ".tmp"

	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		last_error = "无法打开临时文件（错误码 %d）。" % FileAccess.get_open_error()
		return ""
	file.store_string(json_text)
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		last_error = "写入临时文件失败（错误码 %d）。" % write_error
		_remove_if_exists(temp_path)
		return ""

	# 回读校验，确保磁盘上的内容能被正常解析。
	var check := _read_payload(temp_path)
	if check.is_empty():
		last_error = "写入校验失败，笔记文件未被替换。"
		_remove_if_exists(temp_path)
		return ""
	return temp_path


## 从备份恢复后，把当前内存数据写回主文件；不会覆盖仍完好的 .bak。
func _repair_main_from_current() -> bool:
	var temp_path := _write_temp_file()
	if temp_path.is_empty():
		return false
	var main_path := _abs(data_path)
	if FileAccess.file_exists(main_path):
		var remove_error := DirAccess.remove_absolute(main_path)
		if remove_error != OK:
			last_error = "无法替换损坏的主文件（错误码 %d）。" % remove_error
			_remove_if_exists(temp_path)
			return false
	var rename_error := DirAccess.rename_absolute(temp_path, main_path)
	if rename_error != OK:
		last_error = "无法写回主文件（错误码 %d）。" % rename_error
		_remove(temp_path)
		return false
	_main_trusted = true
	return true


# ---------------------------------------------------------------------------
# 内部工具
# ---------------------------------------------------------------------------

func _backup_path() -> String:
	return data_path + ".bak"


func _abs(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func _index_of(id: String) -> int:
	if id.is_empty():
		return -1
	for i in notes.size():
		if notes[i]["id"] == id:
			return i
	return -1


func _generate_id() -> String:
	for _attempt in 16:
		var candidate := "n_%x%04x" % [Time.get_ticks_usec(), randi() & 0xffff]
		if _index_of(candidate) == -1:
			return candidate
	# 理论上不会走到这里，兜底保证唯一。
	return "n_%x_%x" % [Time.get_ticks_usec(), randi()]


func _apply_payload(payload: Dictionary) -> void:
	notes = payload["notes"]
	last_opened_id = payload["last_opened_id"]
	order_ids = payload.get("order_ids", []).duplicate()
	_reconcile_order()


## 解析并校验 JSON。无效时返回空字典；有效的空数据也会返回带有 notes 的字典。
func _read_payload(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	if text.strip_edges().is_empty():
		return {}

	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	var payload: Variant = json.data
	if not (payload is Dictionary):
		return {}
	if not payload.has("notes") or not (payload["notes"] is Array):
		return {}

	var version_value: Variant = payload.get("version", null)
	if not _is_number(version_value):
		return {}
	var version := int(version_value)
	if version < 1 or version > SCHEMA_VERSION:
		return {}

	var parsed_notes: Array = []
	var seen_ids: Dictionary = {}
	for raw in payload["notes"]:
		if not (raw is Dictionary):
			return {}
		var note := _normalize_note(raw)
		if note.is_empty():
			return {}
		if seen_ids.has(note["id"]):
			return {}
		seen_ids[note["id"]] = true
		parsed_notes.append(note)

	var raw_last: Variant = payload.get("last_opened_id", "")
	if not (raw_last is String):
		return {}
	var last_id: String = raw_last
	if not seen_ids.has(last_id):
		last_id = ""

	# 手动顺序是可选字段（兼容旧版本数据）；存在时必须是字符串数组。
	var parsed_order: Array = []
	if payload.has("order"):
		var raw_order: Variant = payload["order"]
		if not (raw_order is Array):
			return {}
		for entry in raw_order:
			if not (entry is String):
				return {}
			parsed_order.append(str(entry))

	return {
		"notes": parsed_notes,
		"last_opened_id": last_id,
		"order_ids": parsed_order,
	}


func _normalize_note(raw: Dictionary) -> Dictionary:
	var raw_id: Variant = raw.get("id", null)
	if not (raw_id is String) or str(raw_id).is_empty():
		return {}
	var raw_title: Variant = raw.get("title", null)
	var raw_content: Variant = raw.get("content", null)
	if not (raw_title is String) or not (raw_content is String):
		return {}
	var created_at: Variant = raw.get("created_at", null)
	var updated_at: Variant = raw.get("updated_at", null)
	if not _is_number(created_at) or not _is_number(updated_at):
		return {}
	return {
		"id": raw_id,
		"title": raw_title,
		"content": raw_content,
		"created_at": float(created_at),
		"updated_at": float(updated_at),
	}


func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT


## 把损坏文件复制为 notes.json.corrupt-<时间戳>，返回副本路径（失败为空）。
func _preserve_corrupt_file(source_path: String) -> String:
	var abs_source := _abs(source_path)
	if not FileAccess.file_exists(abs_source):
		return ""
	var directory := abs_source.get_base_dir()
	var file_name := abs_source.get_file()
	var stamp := int(Time.get_unix_time_from_system())
	var target := directory.path_join("%s.corrupt-%d" % [file_name, stamp])
	var suffix := 1
	while FileAccess.file_exists(target):
		target = directory.path_join("%s.corrupt-%d-%d" % [file_name, stamp, suffix])
		suffix += 1
	if DirAccess.copy_absolute(abs_source, target) != OK:
		return ""
	return target


func _remove_if_exists(abs_path: String) -> void:
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)


func _remove(abs_path: String) -> void:
	DirAccess.remove_absolute(abs_path)
