extends Control
## Hosts the Aleph One engine: shows its frames, plays its audio, feeds it input.
##
## Development options, after "--" on the command line:
##   --scenario=<dir>    game data directory
##   --engine-data=<dir> Aleph One's data directory
##   --steps=<steps>     scripted input and screenshots, see test_driver.gd

const CONFIG := "user://host.cfg"

var _engine: AlephOneEngine
var _view: TextureRect
var _message: Label
var _options := {}
var _driver: Node
var _started := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		_options[parts[0]] = parts[1] if parts.size() > 1 else ""

	var background := ColorRect.new()
	background.color = Color.BLACK
	background.set_anchors_preset(PRESET_FULL_RECT)
	add_child(background)

	_view = TextureRect.new()
	_view.set_anchors_preset(PRESET_FULL_RECT)
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_view.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_view)

	_message = Label.new()
	_message.set_anchors_preset(PRESET_FULL_RECT)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_message)

	_engine = AlephOneEngine.new()
	add_child(_engine)

	var scenario: String = _options.get("scenario", _saved_scenario())
	if _is_scenario(scenario):
		_start(scenario)
	else:
		_ask_for_scenario()


func _saved_scenario() -> String:
	var config := ConfigFile.new()
	config.load(CONFIG)
	return config.get_value("data", "scenario", "")


func _is_scenario(path: String) -> bool:
	if path.is_empty():
		return false
	for file in DirAccess.get_files_at(path):
		if file.get_extension().to_lower() in ["scen", "scea", "shps", "shpa"]:
			return true
	return false


func _ask_for_scenario() -> void:
	_message.text = "Choose the folder that contains your game data"
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.dir_selected.connect(_on_scenario_chosen)
	add_child(dialog)
	dialog.popup_centered_ratio(0.8)


func _on_scenario_chosen(path: String) -> void:
	if not _is_scenario(path):
		_message.text = "No map or shapes files were found in that folder"
		return
	var config := ConfigFile.new()
	config.set_value("data", "scenario", path)
	config.save(CONFIG)
	_start(path)


func _start(scenario: String) -> void:
	_message.text = ""
	var user := ProjectSettings.globalize_path("user://aleph_one")
	DirAccess.make_dir_recursive_absolute(user)
	var data: String = _options.get("engine-data", ProjectSettings.globalize_path("res://").path_join("../../data"))
	_started = _engine.start(data.simplify_path(), scenario, user)

	var player := AudioStreamPlayer.new()
	player.stream = AlephOneAudioStream.new()
	add_child(player)
	player.play()

	if _options.has("steps"):
		_driver = preload("res://test_driver.gd").new()
		_driver.engine = _engine
		_driver.steps = String(_options["steps"]).split(";", false)
		add_child(_driver)


func _process(_delta: float) -> void:
	if not _started:
		return
	if _engine.poll_frame():
		_view.texture = _engine.get_texture()
		if _driver:
			_driver.count_frame()
	var url := _engine.take_url()
	if url:
		OS.shell_open(url)
	if not _engine.is_running():
		get_tree().quit(_engine.get_exit_code())


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _engine:
		_engine.release_all_input()


## Converts a position in this control to engine pixels.
func _to_engine(at: Vector2) -> Vector2i:
	var frame := Vector2(_engine.get_frame_size())
	if frame.x <= 0.0 or frame.y <= 0.0:
		return Vector2i.ZERO
	var fit := minf(size.x / frame.x, size.y / frame.y)
	return Vector2i((at - (size - frame * fit) * 0.5) / fit)


func _input(event: InputEvent) -> void:
	if not _started:
		return
	if event is InputEventKey:
		var code := Scancodes.from_event(event)
		if code:
			_engine.send_key(code, event.pressed)
		if event.pressed and event.unicode >= 32:
			_engine.send_text(String.chr(event.unicode))
	elif event is InputEventMouseMotion:
		_engine.send_mouse_motion(_to_engine(event.position), Vector2i(event.relative))
	elif event is InputEventMouseButton:
		var at := _to_engine(event.position)
		match event.button_index:
			MOUSE_BUTTON_LEFT: _engine.send_mouse_button(1, event.pressed, at)
			MOUSE_BUTTON_MIDDLE: _engine.send_mouse_button(2, event.pressed, at)
			MOUSE_BUTTON_RIGHT: _engine.send_mouse_button(3, event.pressed, at)
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed: _engine.send_mouse_wheel(1)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed: _engine.send_mouse_wheel(-1)
