extends Control
## Hosts the Aleph One engine: shows its frames, plays its audio, feeds it input.
##
## Development options, after "--" on the command line:
##   --scenario=<dir>    game data directory
##   --engine-data=<dir> Aleph One's data directory
##   --touch             show the touch controls without a touch screen
##   --steps=<steps>     scripted input and screenshots, see test_driver.gd

var _engine: AlephOneEngine
var _view: TextureRect
var _message: Label
var _touch: TouchControls
var _setup: DataSetup
var _keyboard_shown := false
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

	if _options.has("touch") or DisplayServer.is_touchscreen_available():
		_touch = TouchControls.new()
		_touch.engine = _engine
		add_child(_touch)

	_setup = DataSetup.new()
	_setup.scenario_ready.connect(_start)
	_setup.progress.connect(func(text: String) -> void: _message.text = text)
	add_child(_setup)
	_setup.begin(_options.get("scenario", ""))


func _start(scenario: String) -> void:
	_message.text = ""
	var user := ProjectSettings.globalize_path("user://aleph_one")
	DirAccess.make_dir_recursive_absolute(user)
	var data: String = _options.get("engine-data", _setup.engine_data_dir())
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
	_update_keyboard()
	var alert := _engine.take_alert()
	if alert:
		_message.text = alert
		if _engine.is_running():
			OS.alert(alert)
	if not _engine.is_running():
		_started = false
		if _message.text.is_empty():
			get_tree().quit(_engine.get_exit_code())


## Shows the on-screen keyboard while the engine edits a text field.
func _update_keyboard() -> void:
	var wanted := _engine.is_editing_text()
	if wanted == _keyboard_shown or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return
	_keyboard_shown = wanted
	if wanted:
		DisplayServer.virtual_keyboard_show("")
	else:
		DisplayServer.virtual_keyboard_hide()


func _notification(what: int) -> void:
	if not _engine or not _started:
		return
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_engine.release_all_input()
		NOTIFICATION_APPLICATION_PAUSED:
			_engine.suspend()
		NOTIFICATION_APPLICATION_RESUMED:
			_engine.resume()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_engine.send_key(Scancodes.ESCAPE, true)
			await get_tree().create_timer(0.1).timeout
			_engine.send_key(Scancodes.ESCAPE, false)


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
