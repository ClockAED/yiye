extends SceneTree
## 存储层自动测试：godot --headless --path . --script res://tests/run_tests.gd

const NoteStoreScript = preload("res://scripts/note_store.gd")

var _failures := 0
var _checks := 0
var _test_root := ""


func _init() -> void:
	_test_root = "user://_tests_%d_%d" % [Time.get_ticks_usec(), randi() % 100000]
	print("== NoteStore tests ==")
	_test_fresh_directory()
	_test_roundtrip_and_backup()
	_test_manual_order()
	_test_delete_and_restore()
	_test_corrupt_main_recovers_from_backup()
	_test_missing_main_recovers_from_backup()
	_test_unrecoverable_files_are_preserved()
	_test_invalid_schema_is_rejected()
	_cleanup_dir(ProjectSettings.globalize_path(_test_root))

	if _failures == 0:
		print("OK: %d checks passed." % _checks)
		quit(0)
	else:
		printerr("FAILED: %d of %d checks failed." % [_failures, _checks])
		quit(1)


func _test_fresh_directory() -> void:
	_start("fresh directory")
	var store = _new_store("fresh")
	_expect(store.load_notes(), "fresh directory loads successfully")
	_expect_eq(store.note_count(), 0, "fresh store starts empty")
	_expect_eq(store.last_opened_id, "", "fresh store has no last opened id")
	_expect(not FileAccess.file_exists(store.data_path), "loading does not create a file")


func _test_roundtrip_and_backup() -> void:
	_start("roundtrip, unicode and backup rotation")
	var store = _new_store("roundtrip")
	store.load_notes()

	var first: Dictionary = store.create_note()
	var second: Dictionary = store.create_note()
	var first_id: String = first["id"]
	var second_id: String = second["id"]
	_expect(first_id != second_id, "generated ids are unique")

	var rich_text := "你好，一页。\n\"引号\"、反斜杠 \\、emoji 🌿 与\t制表符。"
	_expect(store.update_note(first_id, "第一篇", rich_text, 100.0), "update existing note")
	_expect(not store.update_note("missing", "x", "y"), "updating unknown note fails")
	_expect(store.update_note(second_id, "第二篇", "短内容", 200.0), "update second note")
	store.last_opened_id = second_id
	_expect(store.save(), "first save succeeds")
	_expect(not FileAccess.file_exists(store.data_path + ".tmp"), "temp file is cleaned up")
	_expect(not FileAccess.file_exists(store.data_path + ".bak"), "no backup exists after first save")

	_expect(store.update_note(first_id, "第一篇（改）", rich_text, 300.0), "edit note again")
	_expect(store.save(), "second save succeeds")
	_expect(FileAccess.file_exists(store.data_path + ".bak"), "backup is created on second save")
	var backup_payload = _read_json(store.data_path + ".bak")
	_expect(not backup_payload.is_empty(), "backup contains valid JSON")
	_expect_eq(_find_note(backup_payload, first_id).get("title", ""), "第一篇", "backup keeps previous version")

	var reloaded = _new_store("roundtrip")
	_expect(reloaded.load_notes(), "reload succeeds")
	_expect_eq(reloaded.note_count(), 2, "two notes persisted")
	_expect_eq(reloaded.get_note(first_id).get("title", ""), "第一篇（改）", "title survives roundtrip")
	_expect_eq(reloaded.get_note(first_id).get("content", ""), rich_text, "unicode/newlines survive roundtrip")
	_expect_eq(reloaded.last_opened_id, second_id, "last opened note persists")
	var sorted: Array = reloaded.all_notes_sorted()
	_expect_eq(sorted[0]["id"], first_id, "notes are sorted by updated time")
	_expect_eq(reloaded.notes[0]["id"], second_id, "storage order is independent from display sort")
	_expect_eq(reloaded.get_note("nope"), {}, "unknown note returns empty dictionary")

	var unique_ids := {}
	var id_store = _new_store("unique_ids")
	for i in 200:
		var note: Dictionary = id_store.create_note()
		unique_ids[note["id"]] = true
	_expect_eq(unique_ids.size(), 200, "ids stay unique in a tight loop")


func _test_manual_order() -> void:
	_start("manual ordering")
	var store = _new_store("manual_order")
	store.load_notes()
	var a: Dictionary = store.create_note("A", "内容 A")
	var b: Dictionary = store.create_note("B", "内容 B")
	var c: Dictionary = store.create_note("C", "内容 C")
	_expect_eq(_ordered_ids(store), [c["id"], b["id"], a["id"]], "new notes are placed at the top")

	_expect(store.update_note(a["id"], "A", "内容 A 更新", Time.get_unix_time_from_system() + 100.0), "edit note for manual order test")
	_expect_eq(store.all_notes_sorted()[0]["id"], a["id"], "all_notes_sorted still sorts by updated time")
	_expect_eq(_ordered_ids(store), [c["id"], b["id"], a["id"]], "editing does not change manual order")

	_expect(store.move_note(a["id"], 0), "move note to top")
	_expect_eq(_ordered_ids(store), [a["id"], c["id"], b["id"]], "move to top applies")
	_expect(store.move_note(a["id"], 99), "move clamps to last position")
	_expect_eq(_ordered_ids(store), [c["id"], b["id"], a["id"]], "move to bottom clamps")
	_expect(store.move_note(b["id"], -5), "move clamps negative index to top")
	_expect_eq(_ordered_ids(store), [b["id"], c["id"], a["id"]], "negative index clamps to top")
	_expect(not store.move_note("missing", 1), "moving an unknown note fails")
	_expect_eq(_ordered_ids(store), [b["id"], c["id"], a["id"]], "manual order after moves")
	_expect_eq(store.all_notes_ordered()[0]["id"], b["id"], "all_notes_ordered reflects manual order")

	var ids_copy: Array = store.get_order_ids()
	ids_copy.clear()
	_expect_eq(_ordered_ids(store), [b["id"], c["id"], a["id"]], "get_order_ids returns a copy")
	_expect(store.save(), "save manual order")
	var payload = _read_json(store.data_path)
	_expect_eq(payload.get("order", []), [b["id"], c["id"], a["id"]], "manual order persisted in payload")

	var reloaded = _new_store("manual_order")
	_expect(reloaded.load_notes(), "reload manual order")
	_expect_eq(_ordered_ids(reloaded), [b["id"], c["id"], a["id"]], "manual order survives restart")

	# 删除中间笔记后撤销：应回到原来的显示位置。
	var snapshot: Dictionary = reloaded.delete_note(c["id"])
	_expect_eq(snapshot.get("order_index", -1), 1, "delete reports manual order index")
	_expect_eq(_ordered_ids(reloaded), [b["id"], a["id"]], "delete removes from manual order")
	_expect(reloaded.restore_note(snapshot["note"], snapshot["index"], snapshot["order_index"]), "restore deleted note with order index")
	_expect_eq(_ordered_ids(reloaded), [b["id"], c["id"], a["id"]], "undo restores manual position")

	# 取消拖动时用 apply_order 恢复原顺序；非法输入不得改动当前顺序。
	_expect(reloaded.apply_order([a["id"], b["id"], c["id"]]), "apply_order replaces order")
	_expect_eq(_ordered_ids(reloaded), [a["id"], b["id"], c["id"]], "apply_order result")
	_expect(not reloaded.apply_order([a["id"], a["id"], b["id"]]), "apply_order rejects duplicates")
	_expect(not reloaded.apply_order([a["id"], b["id"], "missing"]), "apply_order rejects unknown ids")
	_expect(not reloaded.apply_order([a["id"], b["id"]]), "apply_order rejects wrong length")
	_expect_eq(_ordered_ids(reloaded), [a["id"], b["id"], c["id"]], "failed apply_order leaves order unchanged")

	# 旧版本数据没有 order 字段：按更新时间倒序生成默认顺序。
	var legacy_path := _data_path("manual_legacy")
	_write_text(legacy_path, JSON.stringify({
		"version": 1,
		"last_opened_id": "",
		"notes": [
			{"id": "old", "title": "旧", "content": "", "created_at": 1, "updated_at": 10},
			{"id": "new", "title": "新", "content": "", "created_at": 1, "updated_at": 30},
			{"id": "mid", "title": "中", "content": "", "created_at": 1, "updated_at": 20},
		],
	}))
	var legacy = _new_store("manual_legacy")
	_expect(legacy.load_notes(), "legacy payload without order loads")
	_expect_eq(_ordered_ids(legacy), ["new", "mid", "old"], "legacy notes fall back to updated-time order")

	# order 中出现未知、重复或缺失条目时自动校正，不丢弃笔记。
	_write_text(legacy_path, JSON.stringify({
		"version": 1,
		"last_opened_id": "",
		"notes": [
			{"id": "old", "title": "旧", "content": "", "created_at": 1, "updated_at": 10},
			{"id": "new", "title": "新", "content": "", "created_at": 1, "updated_at": 30},
			{"id": "mid", "title": "中", "content": "", "created_at": 1, "updated_at": 20},
		],
		"order": ["old", "ghost", "old"],
	}))
	var repaired = _new_store("manual_legacy")
	_expect(repaired.load_notes(), "order with unknown or duplicate ids still loads")
	_expect_eq(_ordered_ids(repaired), ["old", "new", "mid"], "order is reconciled: valid first, missing appended by updated time")


func _test_delete_and_restore() -> void:
	_start("delete and undo")
	var store = _new_store("delete_restore")
	store.load_notes()
	var a: Dictionary = store.create_note("A", "内容 A")
	var b: Dictionary = store.create_note("B", "内容 B")
	store.update_note(a["id"], "A", "内容 A", 10.0)
	store.update_note(b["id"], "B", "内容 B", 20.0)
	_expect(store.save(), "save before delete")
	var before: String = FileAccess.get_file_as_string(store.data_path)

	var snapshot: Dictionary = store.delete_note(b["id"])
	_expect_eq(snapshot.get("index", -1), 0, "deleted note reports original index")
	_expect_eq(snapshot.get("note", {}).get("content", ""), "内容 B", "snapshot keeps full note")
	_expect(not store.has_note(b["id"]), "note is removed from memory")
	_expect_eq(store.delete_note(b["id"]), {}, "deleting missing note returns empty result")

	_expect(store.restore_note(snapshot["note"], snapshot["index"]), "undo restores note")
	_expect(not store.restore_note(snapshot["note"]), "duplicate restore is rejected")
	_expect_eq(store.notes[0]["id"], b["id"], "note returns to original position")
	_expect_eq(store.note_count(), 2, "count restored")
	_expect(not store.restore_note({"id": "bad"}), "invalid snapshot is rejected")
	_expect(store.save(), "save after restore")
	var reloaded = _new_store("delete_restore")
	reloaded.load_notes()
	_expect_eq(reloaded.notes[0]["id"], b["id"], "restored order persists")
	_expect_eq(reloaded.get_note(b["id"]).get("title", ""), "B", "restored content persists")
	_expect(before.length() > 0, "pre-delete file was readable")


func _test_corrupt_main_recovers_from_backup() -> void:
	_start("corrupt main file falls back to backup")
	var store = _new_store("corrupt_main")
	store.load_notes()
	var safe: Dictionary = store.create_note("安全版本", "仍在备份里")
	store.save()
	store.create_note("第二版", "只在损坏的主文件里")
	_expect(store.save(), "second save builds a valid backup")

	_write_text(store.data_path, "{ this is not valid json")
	var recovered = _new_store("corrupt_main")
	_expect(recovered.load_notes(), "recovery load succeeds through backup")
	_expect(recovered.recovered_from_backup, "recovered_from_backup flag is set")
	_expect_eq(recovered.note_count(), 1, "notes come from backup")
	_expect_eq(recovered.get_note(safe["id"]).get("title", ""), "安全版本", "backup content is loaded")
	_expect(recovered.corrupt_file_backup.length() > 0 and FileAccess.file_exists(recovered.corrupt_file_backup), "corrupt main is preserved")
	_expect_eq(FileAccess.get_file_as_string(recovered.corrupt_file_backup), "{ this is not valid json", "preserved copy keeps corrupt bytes")
	_expect(_read_json(recovered.data_path).size() > 0, "main file is repaired")
	_expect_eq(recovered.last_error, "", "successful recovery has no error")

	# 恢复后的下一次保存应把有效主文件轮换为备份，而不是把损坏内容写进备份。
	recovered.create_note("恢复后的新笔记", "新内容")
	_expect(recovered.save(), "save after recovery succeeds")
	_expect(_read_json(recovered.data_path + ".bak").size() > 0, "backup stays valid after next save")
	var final_store = _new_store("corrupt_main")
	_expect(final_store.load_notes(), "later reload succeeds from main")
	_expect(not final_store.recovered_from_backup, "later reload does not need backup")
	_expect_eq(final_store.note_count(), 2, "later reload sees both post-recovery notes")


func _test_missing_main_recovers_from_backup() -> void:
	_start("missing main file falls back to backup")
	var store = _new_store("missing_main")
	store.load_notes()
	var note: Dictionary = store.create_note("第一版", "内容")
	store.save()
	store.update_note(note["id"], "第二版", "更新", note["updated_at"] + 10.0)
	store.save()

	_expect(DirAccess.remove_absolute(ProjectSettings.globalize_path(store.data_path)) == OK, "delete main to simulate interrupted save")
	var recovered = _new_store("missing_main")
	_expect(recovered.load_notes(), "load succeeds from backup")
	_expect(recovered.recovered_from_backup, "recovery flag is set")
	_expect_eq(recovered.get_note(note["id"]).get("title", ""), "第一版", "backup version is used")
	_expect(FileAccess.file_exists(recovered.data_path), "main file is recreated")
	_expect(recovered.corrupt_file_backup.is_empty(), "no corrupt copy is needed when main was absent")


func _test_unrecoverable_files_are_preserved() -> void:
	_start("both files corrupt")
	var path := _data_path("unrecoverable")
	_write_text(path, "{ definitely broken")
	_write_text(path + ".bak", "also broken")
	var store = _new_store("unrecoverable")
	_expect(not store.load_notes(), "load reports failure")
	_expect(store.load_failed, "load_failed flag is set")
	_expect_eq(store.note_count(), 0, "store starts empty after failure")
	_expect(not store.last_error.is_empty(), "error message is provided")
	_expect(store.corrupt_file_backup.length() > 0 and FileAccess.file_exists(store.corrupt_file_backup), "corrupt main is preserved")
	_expect_eq(FileAccess.get_file_as_string(store.corrupt_file_backup), "{ definitely broken", "corrupt bytes are intact")

	var fresh: Dictionary = store.create_note("重新开始", "新的内容")
	_expect(store.save(), "saving over an unrecoverable directory succeeds")
	var reloaded = _new_store("unrecoverable")
	_expect(reloaded.load_notes(), "new main loads cleanly")
	_expect(not reloaded.recovered_from_backup, "new main does not need backup")
	_expect_eq(reloaded.get_note(fresh["id"]).get("title", ""), "重新开始", "new note is persisted")
	_expect(_read_json(store.data_path + ".bak").is_empty(), "invalid backup is not treated as valid data")


func _test_invalid_schema_is_rejected() -> void:
	_start("schema validation")
	var path := _data_path("invalid_schema")
	_write_text(path, JSON.stringify({"version": 99, "notes": [], "last_opened_id": ""}))
	var future = _new_store("invalid_schema")
	_expect(not future.load_notes(), "future schema version is rejected instead of misread")
	_expect(future.corrupt_file_backup.length() > 0, "rejected file is preserved")

	_write_text(path, JSON.stringify({
		"version": 1,
		"last_opened_id": "missing",
		"notes": [{"id": "a", "title": "标题", "content": "正文", "created_at": 1, "updated_at": 2}],
	}))
	var valid = _new_store("invalid_schema")
	_expect(valid.load_notes(), "valid payload loads, ignoring stale corrupt backup")
	_expect_eq(valid.note_count(), 1, "one note loaded")
	_expect_eq(valid.last_opened_id, "", "unknown last_opened_id is cleared")

	_write_text(path, JSON.stringify({
		"version": 1,
		"notes": [{"id": "a", "title": 5, "content": "x", "created_at": 1, "updated_at": 2}],
	}))
	var bad_type = _new_store("invalid_schema")
	_expect(not bad_type.load_notes(), "wrong field type invalidates the payload")

	_write_text(path, JSON.stringify({
		"version": 1,
		"notes": [],
		"last_opened_id": "",
		"order": "not-an-array",
	}))
	var bad_order = _new_store("invalid_schema")
	_expect(not bad_order.load_notes(), "order of wrong type invalidates the payload")

	_write_text(path, JSON.stringify({
		"version": 1,
		"notes": [],
		"last_opened_id": "",
		"order": [1, 2],
	}))
	var bad_order_entry = _new_store("invalid_schema")
	_expect(not bad_order_entry.load_notes(), "non-string order entry invalidates the payload")


# ---------------------------------------------------------------------------
# 测试辅助
# ---------------------------------------------------------------------------

func _start(name: String) -> void:
	print("- ", name)


func _new_store(folder: String):
	var store = NoteStoreScript.new(_data_path(folder))
	return store


func _ordered_ids(store) -> Array:
	var ids: Array = []
	for note in store.all_notes_ordered():
		ids.append(note["id"])
	return ids


func _data_path(folder: String) -> String:
	return _test_root.path_join(folder).path_join("notes.json")


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("  FAIL: ", message)


func _expect_eq(actual: Variant, expected: Variant, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("  FAIL: %s (expected %s, got %s)" % [message, str(expected), str(actual)])


func _write_text(path: String, text: String) -> void:
	var absolute := ProjectSettings.globalize_path(path)
	var directory := absolute.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(absolute, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _read_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	# 测试会故意传入损坏文件；先做最基础的外形判断，避免引擎打印预期内的解析错误。
	if not text.strip_edges().begins_with("{"):
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	if json.data is Dictionary:
		return json.data
	return {}


func _find_note(payload: Dictionary, id: String) -> Dictionary:
	for note in payload.get("notes", []):
		if note.get("id", "") == id:
			return note
	return {}


func _cleanup_dir(abs_dir: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	for file_name in DirAccess.get_files_at(abs_dir):
		DirAccess.remove_absolute(abs_dir.path_join(file_name))
	for child in DirAccess.get_directories_at(abs_dir):
		_cleanup_dir(abs_dir.path_join(child))
	DirAccess.remove_absolute(abs_dir)
