extends SceneTree

const DEFAULT_CAPTURE_PATH := "user://artifacts/campaign_map.png"
const DEFAULT_SETTLE_FRAMES := 6

var _capture_enabled := false
var _capture_path := DEFAULT_CAPTURE_PATH
var _settle_frames := DEFAULT_SETTLE_FRAMES

func _initialize() -> void:
	_parse_args(OS.get_cmdline_args())
	call_deferred("_run")


func _parse_args(args: PackedStringArray) -> void:
	for arg in args:
		if arg == "--capture":
			_capture_enabled = true
		elif arg.begins_with("--capture-path="):
			_capture_enabled = true
			_capture_path = arg.trim_prefix("--capture-path=")
		elif arg.begins_with("--settle-frames="):
			_settle_frames = max(1, int(arg.trim_prefix("--settle-frames=")))


func _run() -> void:
	var packed_scene := load("res://main.tscn") as PackedScene
	if packed_scene == null:
		push_error("Smoke test failed: unable to load res://main.tscn")
		quit(2)
		return

	var change_err := change_scene_to_packed(packed_scene)
	if change_err != OK:
		push_error("Smoke test failed: change_scene_to_packed returned %d" % change_err)
		quit(3)
		return

	for _i in _settle_frames:
		await process_frame

	if _capture_enabled:
		var capture_err := _capture_viewport_png(_capture_path)
		if capture_err != OK:
			push_error("Screenshot capture failed with error %d" % capture_err)
			quit(4)
			return
		print("Saved screenshot to: %s" % _capture_path)

	print("Godot smoke test completed successfully.")
	quit(0)


func _capture_viewport_png(path: String) -> Error:
	var global_path := ProjectSettings.globalize_path(path)
	var base_dir := global_path.get_base_dir()
	var mkdir_err := DirAccess.make_dir_recursive_absolute(base_dir)
	if mkdir_err != OK:
		return mkdir_err

	var viewport := get_root().get_viewport()
	if viewport == null:
		return ERR_DOES_NOT_EXIST

	var image := viewport.get_texture().get_image()
	if image == null:
		return ERR_CANT_CREATE

	return image.save_png(global_path)
