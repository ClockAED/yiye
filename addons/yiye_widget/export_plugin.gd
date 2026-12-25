@tool
extends EditorPlugin
## Editor-side packaging for the Yiye Android home screen widgets.
##
## The actual Android code lives in native/android_widget and is compiled to
## yiye_widget.aar next to this script by tools/build_widget_plugin.ps1. This
## export plugin hands that AAR to Godot's Android (Gradle) exporter.


var _export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	if _export_plugin != null:
		remove_export_plugin(_export_plugin)
		_export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:
	const PLUGIN_NAME := "YiyeWidget"
	# Relative to the project's addons directory (res://addons).
	const AAR_RELATIVE_PATH := "yiye_widget/yiye_widget.aar"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray([AAR_RELATIVE_PATH])

	func _get_name() -> String:
		return PLUGIN_NAME
