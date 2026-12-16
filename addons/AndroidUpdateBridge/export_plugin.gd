@tool
extends EditorPlugin

var _android_export_plugin: EditorExportPlugin


func _enter_tree() -> void:
	_android_export_plugin = AndroidUpdateExportPlugin.new()
	add_export_plugin(_android_export_plugin)


func _exit_tree() -> void:
	if is_instance_valid(_android_export_plugin):
		remove_export_plugin(_android_export_plugin)
	_android_export_plugin = null


class AndroidUpdateExportPlugin extends EditorExportPlugin:
	func _supports_platform(platform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_name() -> String:
		return "TheresianAndroidUpdateBridge"

	func _get_android_libraries(_platform, debug: bool) -> PackedStringArray:
		var build_flavor := "debug" if debug else "release"
		return PackedStringArray(["AndroidUpdateBridge/bin/%s/AndroidUpdateBridge-%s.aar" % [build_flavor, build_flavor]])

	func _get_android_dependencies(_platform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["org.godotengine:godot:4.6.1.stable"])
