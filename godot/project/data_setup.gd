class_name DataSetup
extends Control
## Makes the engine's own files and the player's game data available as real
## files, which is what the engine reads. Builds packed with game_data.zip start
## straight away; without it the player chooses a zip, or a folder on desktop.

signal scenario_ready(path: String)
signal progress(part: float) # 0 to 1, while the bundled files are unpacked

const CONFIG := "user://host.cfg"
const ENGINE_ZIP := "res://engine_data.zip"
const ENGINE_DIR := "user://engine_data"
const GAME_DIR := "user://game_data"
const BUNDLED_ZIP := "res://game_data.zip"
const BUNDLED_DIR := "user://bundled_game_data"
const DATA_TYPES := ["scen", "scea", "shps", "shpa"]

var _label: Label
var _panel: VBoxContainer
var _work := 0.0 # bytes to copy and unpack
var _work_done := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE


func begin(requested: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not OS.has_feature("editor"):
		_plan("engine", ENGINE_ZIP, ENGINE_DIR)
	_plan("game", BUNDLED_ZIP, BUNDLED_DIR)
	# In the editor the engine's data is read straight from the repository.
	if not OS.has_feature("editor") and not await _unpack("engine", ENGINE_ZIP, ENGINE_DIR):
		push_error("The engine's data files are missing from this build")
	await _unpack("game", BUNDLED_ZIP, BUNDLED_DIR)
	var config := ConfigFile.new()
	config.load(CONFIG)
	for path in [requested, config.get_value("data", "scenario", ""), ProjectSettings.globalize_path(BUNDLED_DIR)]:
		if is_scenario(path):
			scenario_ready.emit(path)
			return
	_show_prompt()


func engine_data_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://").path_join("../../data").simplify_path()
	return ProjectSettings.globalize_path(ENGINE_DIR)


static func is_scenario(path: String) -> bool:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path):
		return false
	for file in DirAccess.get_files_at(path):
		if file.get_extension().to_lower() in DATA_TYPES:
			return true
	return false


func _is_unpacked(section: String, source: String, target: String) -> bool:
	var config := ConfigFile.new()
	config.load(CONFIG)
	return config.get_value(section, "stamp", "") == FileAccess.get_file_as_string(source + ".md5") and DirAccess.dir_exists_absolute(target)


## Counts a zip's work, once for copying it and once for unpacking it.
func _plan(section: String, source: String, target: String) -> void:
	if FileAccess.file_exists(source) and not _is_unpacked(section, source, target):
		_work += 2.0 * FileAccess.open(source, FileAccess.READ).get_length()


func _advance(bytes: float) -> void:
	_work_done += bytes
	if _work > 0.0:
		progress.emit(_work_done / _work)


## Unpacks a bundled zip, unless this exact zip was unpacked on an earlier run.
func _unpack(section: String, source: String, target: String) -> bool:
	if not FileAccess.file_exists(source):
		return false
	if _is_unpacked(section, source, target):
		return true
	var bytes := FileAccess.open(source, FileAccess.READ).get_length()
	# The APK compresses the zip, which makes seeking in it very slow, so unpack
	# from a plain copy.
	var copy := "user://unpacking.zip"
	var zip := ZIPReader.new()
	var done := await _copy(source, copy) and zip.open(copy) == OK and await _extract(zip, "", target, bytes)
	zip.close()
	DirAccess.remove_absolute(copy)
	if done:
		var config := ConfigFile.new()
		config.load(CONFIG)
		config.set_value(section, "stamp", FileAccess.get_file_as_string(source + ".md5"))
		config.save(CONFIG)
	return done


func _copy(source: String, target: String) -> bool:
	var from := FileAccess.open(source, FileAccess.READ)
	var to := FileAccess.open(target, FileAccess.WRITE)
	if from == null or to == null:
		return false
	var left := from.get_length()
	var shown := Time.get_ticks_msec()
	while left > 0:
		if Time.get_ticks_msec() - shown > 50: # keep the bar moving
			await get_tree().process_frame
			shown = Time.get_ticks_msec()
		var block := from.get_buffer(mini(left, 1 << 20))
		if block.is_empty() or not to.store_buffer(block):
			return false
		left -= block.size()
		_advance(block.size())
	to.close() # the caller opens it next
	return true


func _show_prompt() -> void:
	var background := ColorRect.new()
	background.color = Color(0.02, 0.05, 0.03)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(background)
	_panel = VBoxContainer.new()
	_panel.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_theme_constant_override("separation", 28)
	add_child(_panel)

	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", 26)
	_label.text = "Marathon's game data is needed.\nChoose a .zip that contains the original files\n(Map, Shapes, Sounds and so on)."
	_panel.add_child(_label)
	_add_button("Choose .zip", FileDialog.FILE_MODE_OPEN_FILE)
	if not OS.has_feature("mobile"):
		_add_button("Choose folder", FileDialog.FILE_MODE_OPEN_DIR)


func _add_button(text: String, mode: FileDialog.FileMode) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(320, 80)
	button.size_flags_horizontal = SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 28)
	button.pressed.connect(_choose.bind(mode))
	_panel.add_child(button)


func _choose(mode: FileDialog.FileMode) -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	if mode == FileDialog.FILE_MODE_OPEN_FILE:
		dialog.filters = ["*.zip;Zip archive;application/zip"]
	dialog.file_selected.connect(_import_zip)
	dialog.dir_selected.connect(_use_folder)
	add_child(dialog)
	dialog.popup_centered_ratio(0.8)


func _use_folder(path: String) -> void:
	if is_scenario(path):
		_finish(path)
	else:
		_label.text = "No map or shapes files were found in that folder."


func _import_zip(path: String) -> void:
	_label.text = "Importing. This can take a moment..."
	await get_tree().process_frame
	await get_tree().process_frame
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		_label.text = "That file could not be opened as a zip."
		return
	var root := _find_root(zip)
	if root == "?":
		_label.text = "No map or shapes files were found in that zip."
		return
	if await _extract(zip, root, GAME_DIR):
		_finish(ProjectSettings.globalize_path(GAME_DIR))
	else:
		_label.text = "The files could not be saved. Is there enough free space?"


func _finish(path: String) -> void:
	var config := ConfigFile.new()
	config.load(CONFIG)
	config.set_value("data", "scenario", path)
	config.save(CONFIG)
	for child in get_children():
		child.queue_free()
	scenario_ready.emit(path)


## The outermost folder in the zip holding game data, or "?" if there is none.
func _find_root(zip: ZIPReader) -> String:
	var root := "?"
	for file in zip.get_files():
		if file.get_extension().to_lower() in DATA_TYPES and not file.begins_with("__MACOSX"):
			var folder := file.get_base_dir()
			if root == "?" or folder.count("/") < root.count("/"):
				root = folder
	return root


## The bytes are what the whole zip counts for in the progress shown.
func _extract(zip: ZIPReader, root: String, target: String, bytes := 0.0) -> bool:
	var prefix := "" if root.is_empty() else root + "/"
	var shown := Time.get_ticks_msec()
	var files := zip.get_files()
	for file in files:
		_advance(bytes / files.size())
		if Time.get_ticks_msec() - shown > 100: # keep the app responsive
			await get_tree().process_frame
			shown = Time.get_ticks_msec()
		if file.ends_with("/") or not file.begins_with(prefix):
			continue
		var name := file.trim_prefix(prefix)
		if name.is_absolute_path() or ".." in name.split("/") or "\\" in name:
			continue # never write outside the target
		var path := target.path_join(name)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var out := FileAccess.open(path, FileAccess.WRITE)
		if out == null or not out.store_buffer(zip.read_file(file)):
			return false
	return true
