extends Control
## Hosts the Aleph One engine: shows its frames, plays its audio, feeds it input.
##
## Development options, after "--" on the command line:
##   --scenario=<dir>    game data directory
##   --engine-data=<dir> Aleph One's data directory
##   --user=<dir>        keep saves and settings there, for tests
##   --engine-args=<..>  passed to the engine, separated by spaces
##   --view=<w>x<h>      screen size to pretend in headless runs
##   --touch             show the touch controls without a touch screen
##                       (Ctrl+T switches them while running; the mouse is a finger)
##   --classic-menus     Aleph One's own menus instead of ours
##   --quiet-window      keep the window off the screen and unfocused, to take
##                       pictures of it without disturbing anyone
##   --steps=<steps>     scripted input and screenshots, see test_driver.gd
##   --steps=@<file>     the same, from a file
##   --live=<file>       with --steps, also run commands appended to this file

var _engine: AlephOneEngine
var _view: TextureRect
var _message: Label
var _touch: TouchControls
var _menus: GameMenus
var _pad: GamePad
var _card: LevelCard
var _frame_rate: Label
var _frames := 0
var _frames_since := 0
var _setup: DataSetup
var _loading: LoadingScreen # gone once the game has shown a picture
var _keyboard_shown := false
var _options := {}
var _driver: Node
var _started := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		_options[parts[0]] = parts[1] if parts.size() > 1 else ""

	if DisplayServer.get_name() == "headless":
		var view := String(_options.get("view", "1280x720")).split("x")
		get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		get_window().content_scale_size = Vector2i(int(view[0]), int(view[1]))

	if _options.has("quiet-window"):
		get_window().unfocusable = true
		get_window().position = Vector2i(-6000, 0)
		var view := String(_options.get("view", "1280x720")).split("x")
		get_window().size = Vector2i(int(view[0]), int(view[1]))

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

	_touch = TouchControls.new()
	_touch.engine = _engine
	if _options.has("user"):
		_touch.layout.path = String(_options["user"]).path_join("controls.cfg")
		_touch.options.path = String(_options["user"]).path_join("touch.cfg")
	_card = LevelCard.new()
	_card.engine = _engine
	_card.options = _touch.options
	add_child(_card)
	if not _options.has("classic-menus"):
		_engine.set_host_menus(true)
		_touch.offer_editor = false
		_menus = GameMenus.new()
		_menus.engine = _engine
		_menus.touch = _touch
		add_child(_menus)
	add_child(_touch)
	_use_touch(_options.has("touch") or OS.has_feature("mobile"))

	_pad = GamePad.new()
	_pad.engine = _engine
	_pad.touch = _touch
	_pad.menus = _menus
	if _options.has("user"):
		_pad.map.path = String(_options["user"]).path_join("controller.cfg")
	if _menus:
		_menus.pad = _pad
	_pad.taken_up.connect(_use_touch.bind(false))
	_pad.put_down.connect(func() -> void: _use_touch(_options.has("touch") or OS.has_feature("mobile")))
	add_child(_pad)

	var rumble := Rumble.new()
	rumble.engine = _engine
	rumble.touch = _touch
	rumble.log_buzzes = _options.has("steps")
	add_child(rumble)

	_frame_rate = Label.new()
	_frame_rate.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	_frame_rate.add_theme_color_override("font_outline_color", Color.BLACK)
	_frame_rate.add_theme_constant_override("outline_size", 6)
	_frame_rate.hide()
	add_child(_frame_rate)

	_loading = LoadingScreen.new()
	add_child(_loading)

	_setup = DataSetup.new()
	_setup.scenario_ready.connect(_start)
	_setup.progress.connect(_loading.show_progress)
	add_child(_setup)
	_setup.begin(_options.get("scenario", ""))


func _start(scenario: String) -> void:
	_message.text = ""
	var user := String(_options.get("user", ProjectSettings.globalize_path("user://aleph_one")))
	DirAccess.make_dir_recursive_absolute(user)
	_apply_display_defaults(user, scenario)
	_engine.set_display_size(_display_size())
	var data: String = _options.get("engine-data", _setup.engine_data_dir())
	_started = _engine.start(data.simplify_path(), scenario, user,
			String(_options.get("engine-args", "")).split(" ", false))

	var player := AudioStreamPlayer.new()
	player.stream = AlephOneAudioStream.new()
	add_child(player)
	player.play()

	if _options.has("steps"):
		_driver = preload("res://test_driver.gd").new()
		_driver.engine = _engine
		var steps := String(_options["steps"])
		if steps.begins_with("@"):
			steps = FileAccess.get_file_as_string(steps.substr(1))
		_driver.steps = steps.split(";", false)
		_driver.live_file = String(_options.get("live", ""))
		add_child(_driver)


## The picture takes the window's shape. The engine draws in software, so its
## height is limited to keep the frame rate up.
func _display_size() -> Vector2i:
	var window := Vector2(get_window().size)
	if DisplayServer.get_name() == "headless":
		window = get_viewport_rect().size
	var height := clampf(window.y, 480.0, 720.0 if OS.has_feature("mobile") else 1080.0)
	var width := maxf(height * window.x / maxf(window.y, 1.0), 640.0)
	return Vector2i(int(width) & ~3, int(height) & ~1)


## Marathon's own defaults are a 4:3 view inside a frame, at 30 frames a second.
## Start with its widescreen HUD at 60 instead. This is done once, so either can
## be changed back in Preferences.
func _apply_display_defaults(user: String, scenario: String) -> void:
	var done := user.path_join("widescreen_applied")
	var saved := user.path_join("Marathon Preferences")
	if FileAccess.file_exists(done):
		return
	var source := saved
	if not FileAccess.file_exists(saved):
		source = scenario.path_join("Scripts/Default Preferences.xml")
	var text := FileAccess.get_file_as_string(source)
	if text.is_empty():
		return
	text = RegEx.create_from_string("\\s*<disable_plugin path=\"[^\"]*Enhanced HUD\"\\s*/>").sub(text, "", true)
	text = RegEx.create_from_string("(<graphics\\b[^>]*?)\\s+fps_target=\"[^\"]*\"").sub(text, "$1")
	text = text.replace("<graphics ", "<graphics fps_target=\"60\" ")
	var out := FileAccess.open(saved, FileAccess.WRITE)
	if out and out.store_string(text):
		FileAccess.open(done, FileAccess.WRITE)


func _process(_delta: float) -> void:
	if not _started:
		return
	if _engine.poll_frame():
		_view.texture = _engine.get_texture()
		_leave_loading()
		_frames += 1
		if _driver:
			_driver.count_frame()
	var url := _engine.take_url()
	if url:
		OS.shell_open(url)
	_update_keyboard()
	_update_mouse()
	_update_frame_rate()
	_engine.set_hud_size(_touch.options.value("hud_size"))
	_engine.set_terminal_text(_touch.options.value("terminal_text"))
	var alert := _engine.take_alert()
	if alert:
		_message.text = alert
		_leave_loading()
		if _engine.is_running():
			OS.alert(alert)
	if not _engine.is_running():
		_started = false
		if _message.text.is_empty():
			get_tree().quit(_engine.get_exit_code())


## Desktop starts with keyboard and mouse, and changes over at the first touch.
func _use_touch(on: bool) -> void:
	if on and _pad:
		_pad.release()
	_touch.enabled = on
	Input.emulate_touch_from_mouse = on and not OS.has_feature("mobile")


func _leave_loading() -> void:
	if is_instance_valid(_loading):
		_loading.leave()


func _update_frame_rate() -> void:
	_frame_rate.visible = _touch.options.is_on("show_fps") and _engine.get_state() != AlephOneEngine.STATE_MENU
	var now := Time.get_ticks_msec()
	if now - _frames_since >= 1000:
		_frame_rate.text = "%d fps" % roundi(_frames * 1000.0 / (now - _frames_since))
		_frames = 0
		_frames_since = now


## Holds the mouse while playing, so that looking around never hits a screen edge.
func _update_mouse() -> void:
	if OS.has_feature("mobile"):
		return
	var hold := _engine.get_state() == AlephOneEngine.STATE_PLAYING and not _touch.enabled and get_window().has_focus()
	var mode := Input.MOUSE_MODE_CAPTURED if hold else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != mode:
		Input.mouse_mode = mode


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
			if not _touch.editor:
				_engine.resume()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if _touch.editor:
				_touch.editor.ask_cancel()
				return
			if _menus and _menus.visible:
				_menus.back()
				return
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
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.physical_keycode == KEY_T:
		_use_touch(not _touch.enabled)
		return
	if event is InputEventScreenTouch and event.device != InputEvent.DEVICE_ID_EMULATION and not _touch.enabled:
		_use_touch(true)
	if _touch.editor:
		return
	if _menus and _menus.visible: # the game hears nothing while they are open
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
			_menus.back()
		return
	if event is InputEventMouse and _touch.enabled and _engine.get_state() != AlephOneEngine.STATE_MENU:
		return # the mouse is standing in for a finger
	if event is InputEventKey:
		var code := Scancodes.from_event(event)
		if code:
			_engine.send_key(code, event.pressed)
		if event.pressed and event.unicode >= 32:
			_engine.send_text(String.chr(event.unicode))
	elif event is InputEventMouseMotion:
		_engine.send_mouse_motion(_to_engine(event.position), Vector2i(event.screen_relative))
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
