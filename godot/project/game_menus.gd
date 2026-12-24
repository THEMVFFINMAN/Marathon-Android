class_name GameMenus
extends Control
## The menus, drawn over the engine in the style of the iOS port. The engine
## says when the main menu or the pause menu belongs on screen (get_menu) and
## carries out what is picked (menu_command). Its own menus still handle network
## games and the rarer settings.

const MULTIPLAYER := false # untested, so JOIN and GATHER are hidden for now
const Word := MenuParts.Word
const DIFFICULTIES := [["EASY", "easy", 1], ["NORMAL", "normal", 2],
	["MAJOR DAMAGE", "major_damage", 3], ["TOTAL CARNAGE", "total_carnage", 4]]

const TOUCH_HELP := [
	["Move", "Touch the left half and slide. A light push walks, a full push runs."],
	["Look", "Slide on the right half. Look speed is in Preferences."],
	["FIRE and ALT", "The two triggers, and BOTH for the two together. Slide from any of them to aim while firing."],
	["USE", "Appears when there is something to use, and says what: DOOR, SWITCH, READ, SAVE or CHARGE."],
	["NEXT and PREV", "Change weapon. Hold either to pick from all of them."],
	["MAP", "Shows the map, with + and - to zoom. Press it again to go back."],
	["In a terminal", "NEXT and BACK turn the pages. EXIT leaves."],
	["More", "Preferences, then TOUCH, has tap to fire, auto-fire and tilt aiming."],
	["Move the buttons", "Pause, then REARRANGE BUTTONS."],
]
const TOUCH_SWITCHES := [ # label, option, what it does
	["Tap to fire", "tap_fire", "Tap the right side to shoot once. Tap, then touch and hold, to keep shooting."],
	["High taps use ALT", "high_taps", "With tap to fire: taps on the upper part of the screen pull the second trigger."],
	["Auto-fire", "auto_fire", "Shoots by itself while an enemy is in your sights."],
	["Lift to use", "lift_use", "Letting go of the stick opens the door or works the switch in front of you."],
	["Tilt to aim", "tilt", "Turn the phone to look around. Needs a phone with a gyroscope."],
]
const PAD_HELP := [ # {action} stands for the buttons that do it
	["Move", "Left stick. A light push walks, a full push runs."],
	["Look", "Right stick. Look speed is in Preferences."],
	["Fire", "{fire}, and {alt} for the second trigger. {both} pulls both."],
	["Use", "{use}: opens doors, works switches and saves at pattern buffers."],
	["Weapons", "{next}, and back with {prev}. Hold one to pick with the right stick."],
	["Map", "{map}. Zoom with {zoom_in} and {zoom_out}."],
	["Pause", "{pause}"],
	["Change these", "Preferences, then CONTROLLER."],
	["In a terminal", "A goes on, D-pad up goes back, B leaves."],
	["Touch controls", "Touch the screen to bring them back."],
]
const PRESS_NOW := "Press a button"
const CHEATS := [ # label, cheat, what it says afterwards
	["FULL SHIELDS", "shields", "Triple shields and full oxygen."],
	["AMMO", "ammo", "Ammunition for every weapon."],
	["ALL WEAPONS", "weapons", "Every weapon."],
	["INVINCIBLE", "invincible", "Nothing hurts you for a while."],
	["SAVE GAME", "save", "The game is saved."],
]
const KEYBOARD_HELP := [
	["Move", "W A S D. Hold Ctrl to run."],
	["Look", "Mouse, or the arrow keys."],
	["Fire", "Left and right mouse buttons, or Space and Shift."],
	["Use", "Tab opens doors, switches, terminals, and the pattern buffers that save your game."],
	["Weapons", "R and F, or the mouse wheel."],
	["Map", "M"],
	["Pause", "Escape"],
	["Touch controls", "Ctrl+T turns them on and off."],
]
const ABOUT := """Marathon is by Bungie. Copyright Bungie, Inc.

This is Marathon-Android: the Aleph One engine running inside Godot. \
Aleph One is free software under the GNU General Public License, version 3 or \
later, and comes with no warranty. The source code is at
github.com/THEMVFFINMAN/Marathon-Android

Menu artwork from the iOS port of Marathon by Daniel Blezek, Soli Deo Gloria \
Productions and TrajansRow. Text in Squarish Sans CT by Tim Larson, under the \
Open Font License."""

var engine: AlephOneEngine
var touch: TouchControls
var pad: GamePad

var _background: Texture2D = load("res://ui/background.png")
var _menu := AlephOneEngine.MENU_NONE
var _page := ""
var _content: Control
var _question: Control
var _on_yes: Callable
var _cover_until := 0 # keeps the engine's own menu out of sight while a game starts
var _saves_shown := -1
var _levels_shown := -1
var _cursor: Control # what a game controller is on, or null
var _marker := Panel.new()
var _chosen: MenuParts.SaveRow


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	theme = Theme.new()
	theme.default_font = load("res://ui/squarish_sans.ttf")
	theme.default_font_size = 24
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(MenuParts.LINE, 0.12)
	frame.border_color = MenuParts.LINE
	frame.set_border_width_all(3)
	frame.set_corner_radius_all(8)
	_marker.add_theme_stylebox_override("panel", frame)
	_marker.mouse_filter = MOUSE_FILTER_IGNORE
	_marker.hide()
	add_child(_marker)
	hide()


func _process(_delta: float) -> void:
	var menu := engine.get_menu() if engine.is_running() else AlephOneEngine.MENU_NONE
	if menu != _menu:
		_menu = menu
		if menu != AlephOneEngine.MENU_NONE:
			engine.release_all_input()
			_cover_until = 0
			open("main" if menu == AlephOneEngine.MENU_MAIN else "pause")
	if _cover_until and (Time.get_ticks_msec() > _cover_until or engine.is_showing_picture()
			or engine.get_state() != AlephOneEngine.STATE_MENU):
		_cover_until = 0
	if menu == AlephOneEngine.MENU_NONE and _content:
		_clear()
	visible = (menu != AlephOneEngine.MENU_NONE or _cover_until > 0) and not touch.editor
	if _page == "load" and engine.get_saved_games_serial() != _saves_shown:
		open("load")
	elif _page == "new" and engine.get_levels_serial() != _levels_shown:
		open("new")
	_place_marker()


func _draw() -> void:
	if _cover_until:
		draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	elif _menu == AlephOneEngine.MENU_PAUSED:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0.01, 0.04, 0.78))
	elif _menu == AlephOneEngine.MENU_MAIN:
		draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
		var extent := _background.get_size() * maxf(size.x / _background.get_width(), size.y / _background.get_height())
		draw_texture_rect(_background, Rect2((size - extent) * 0.5, extent), false)


func _clear() -> void:
	if pad:
		pad.catching = Callable()
	for old: Control in [_content, _question]:
		if old:
			remove_child(old)
			old.queue_free()
	_content = null
	_question = null
	_chosen = null
	_page = ""
	queue_redraw()


func open(page: String) -> void:
	_clear()
	_page = page
	_content = MarginContainer.new()
	_content.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_content.mouse_filter = MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right"]:
		_content.add_theme_constant_override(side, int(size.x * 0.05))
	for side: String in ["margin_top", "margin_bottom"]:
		_content.add_theme_constant_override(side, int(size.y * 0.035))
	add_child(_content)
	match page:
		"main": _build_main()
		"new": _build_new()
		"load": _build_load()
		"settings": _build_settings()
		"touch": _build_touch()
		"screen": _build_screen()
		"cheats": _build_cheats()
		"controller": _build_controller()
		"help": _build_help()
		"about": _build_about()
		"pause": _build_pause()


## Escape, or Android's back button.
func back() -> void:
	if _question:
		_answer(false)
	elif _page == "pause":
		_command("resume")
	elif _page == "settings":
		_leave_settings()
	elif _page in ["touch", "screen", "cheats", "controller"]:
		_leave_subpage()
	elif _page != "main" and _content:
		_home()


func _home() -> void:
	open("pause" if _menu == AlephOneEngine.MENU_PAUSED else "main")


func _command(command: String, text := "", value := 0) -> void:
	engine.menu_command(command, text, value)
	if command in ["new", "load", "leave"]:
		_clear()
		_cover_until = Time.get_ticks_msec() + 3000


# --- building blocks

func _column(parent: Control, gap := 4) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", gap)
	column.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(column)
	return column


func _row(parent: Control, gap := 24) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", gap)
	row.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row


func _add_word(parent: Control, word: Word, action: Callable) -> Word:
	word.pressed.connect(action)
	parent.add_child(word)
	return word


func _text(parent: Control, text: String, points := 24, color := MenuParts.PALE) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _heading(parent: Control, text: String) -> void:
	_text(parent, text, 34, MenuParts.LINE).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _picture(parent: Control, file: String, height: float) -> void:
	var picture := TextureRect.new()
	picture.texture = load("res://ui/%s.png" % file)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.custom_minimum_size = Vector2(picture.texture.get_width() * height / picture.texture.get_height(), height)
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(picture)


# --- pages

func _build_main() -> void:
	var page := _column(_content, 10)
	_picture(page, "title", size.y * 0.2)
	var row := _row(page, 28)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	var left := _column(row, 8)
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	_add_word(left, Word.new("NEW GAME", "new_game", 52, 1), func() -> void:
		engine.menu_command("levels")
		open("new"))
	_add_word(left, Word.new("CONTINUE", "continue", 52, 1), _open_saves)
	if MULTIPLAYER:
		_add_word(left, Word.new("JOIN", "join", 40, 1), _command.bind("join"))
		_add_word(left, Word.new("GATHER", "gather", 40, 1), _command.bind("gather"))
	_picture(row, "logo", size.y * 0.34)
	var right := _column(row, 8)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	_add_word(right, Word.new("PREFERENCES", "preferences", 52, 0), open.bind("settings"))
	_add_word(right, Word.new("HELP", "help", 52, 0), open.bind("help"))
	_add_word(right, Word.new("ABOUT", "about", 52, 0), open.bind("about"))
	if not OS.has_feature("mobile"):
		_add_word(right, Word.new("QUIT", "", 52, 0), _command.bind("quit"))


func _build_new() -> void:
	var page := _column(_content, 12)
	_heading(page, "Choose a difficulty")
	_levels_shown = engine.get_levels_serial()
	var levels: Array = engine.get_levels().filter(func(level: Dictionary) -> bool:
		return level.reached or touch.options.is_on("all_levels"))
	var start: MenuParts.ValueSlider # left out when there is nothing to choose
	if levels.size() > 1:
		start = MenuParts.ValueSlider.new("Start on", 0, levels.size() - 1, 1, 0,
				func(index: int) -> String: return levels[index].name)
	for difficulty: Array in DIFFICULTIES:
		_add_word(page, Word.new(difficulty[0], difficulty[1], 56), func() -> void:
			_command("new", str(levels[start.value].number) if start else "0", difficulty[2]))
	if start:
		start.custom_minimum_size.x = 640
		start.size_flags_horizontal = SIZE_SHRINK_CENTER
		page.add_child(start)
	_add_word(page, Word.new("BACK", "back", 46), _home)


func _open_saves() -> void:
	_saves_shown = engine.get_saved_games_serial()
	engine.menu_command("saves")
	open("load")


func _build_load() -> void:
	var fresh := engine.get_saved_games_serial() != _saves_shown
	_saves_shown = engine.get_saved_games_serial()
	var saves: Array = engine.get_saved_games() if fresh else []
	var row := _row(_content, 32)
	var list := _column(row, 10)
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.alignment = BoxContainer.ALIGNMENT_BEGIN
	_heading(list, "Continue saved game")
	if saves.is_empty():
		var note := _text(list, "There are no saved games yet.\nUse a pattern buffer in the game to save." if fresh else "Reading saved games...")
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		note.size_flags_vertical = SIZE_EXPAND_FILL
	else:
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		list.add_child(scroll)
		var rows := _column(scroll, 8)
		rows.size_flags_horizontal = SIZE_EXPAND_FILL
		rows.mouse_filter = MOUSE_FILTER_PASS
		var group := ButtonGroup.new()
		for save: Dictionary in saves:
			var item := MenuParts.SaveRow.new(save)
			item.button_group = group
			item.pressed.connect(func() -> void: _chosen = item)
			rows.add_child(item)
			if not _chosen:
				_chosen = item
				item.button_pressed = true
	var side := _column(row, 18)
	if _chosen:
		_add_word(side, Word.new("LOAD", "load", 56), func() -> void: _command("load", _chosen.save.path))
		_add_word(side, Word.new("DUPLICATE", "duplicate", 46), func() -> void: engine.menu_command("duplicate", _chosen.save.path))
		_add_word(side, Word.new("DELETE", "delete", 46), _ask_delete)
	_add_word(side, Word.new("BACK", "back", 46), _home)


func _ask_delete() -> void:
	var save := _chosen.save
	_ask("Delete this saved game?\n%s, saved %s" % [save.level, save.time],
			func() -> void: engine.menu_command("delete", save.path))


func _build_settings() -> void:
	var page := _column(_content, 8)
	_heading(page, "Preferences")
	var row := _row(page, 48)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	var left := _column(row, 10)
	var right := _column(row, 10)
	for column: Control in [left, right]:
		column.size_flags_horizontal = SIZE_EXPAND_FILL
	var percent := func(value: int) -> String: return "%d%%" % value
	_add_slider(left, "Look speed", "look_speed", 10, 300, 10, percent)
	_add_option_slider(left, "Up and down, compared to that", "look_up", 20, 200, percent)
	_add_slider(left, "Sound", "sound", 0, 20, 1, func(value: int) -> String: return "%d%%" % (value * 5))
	_add_slider(left, "Music", "music", 0, 40, 1, func(value: int) -> String: return "%d%%" % roundi(value * 2.5))
	_add_slider(left, "Brightness", "brightness", 0, 7, 1, func(value: int) -> String: return "%d of 8" % (value + 1))
	_add_switch(right, "Crosshairs", "crosshairs")
	_add_switch(right, "Invert up and down", "invert_look")
	_add_switch(right, "Level the view when moving", "auto_recenter")
	_add_switch(right, "Switch to new weapons", "auto_switch")
	var end := _row(page, 36)
	_add_word(end, Word.new("ACCEPT", "accept", 48), _leave_settings)
	_add_word(end, Word.new("SCREEN", "", 48), _open_subpage.bind("screen"))
	if touch.enabled:
		_add_word(end, Word.new("TOUCH", "", 48), _open_subpage.bind("touch"))
	if touch.pad_in_use or not Input.get_connected_joypads().is_empty():
		_add_word(end, Word.new("CONTROLLER", "", 48), _open_subpage.bind("controller"))
	_add_word(end, Word.new("CHEATS", "", 48), _open_subpage.bind("cheats"))
	if _menu == AlephOneEngine.MENU_MAIN:
		_add_word(end, Word.new("MORE", "", 48), func() -> void:
			engine.menu_command("apply")
			_command("classic"))


func _build_touch() -> void:
	var options := touch.options
	var page := _column(_content, 8)
	_heading(page, "Touch controls")
	var row := _row(page, 48)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	var left := _column(row, 4)
	var right := _column(row, 4)
	for column: Control in [left, right]:
		column.size_flags_horizontal = SIZE_EXPAND_FILL
	for i in TOUCH_SWITCHES.size():
		var line: Array = TOUCH_SWITCHES[i]
		_add_option(left if i < 3 else right, line[0], line[1], line[2])
	var percent := func(value: int) -> String: return "%d%%" % value
	_add_option_slider(right, "Tilt speed", "tilt_speed", 20, 300, percent)
	_add_option(right, "Vibration", "vibration")
	_add_option_slider(left, "How solid the buttons look", "button_opacity", 20, 100, percent)
	var end := _row(page, 36)
	_add_word(end, Word.new("BACK", "back", 46), _leave_subpage)
	_add_word(end, Word.new("REARRANGE", "rearrange", 42), func() -> void:
		options.save()
		touch.open_editor())


func _build_screen() -> void:
	var page := _column(_content, 8)
	_heading(page, "Screen")
	var row := _row(page, 48)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	var left := _column(row, 8)
	var right := _column(row, 8)
	for column: Control in [left, right]:
		column.size_flags_horizontal = SIZE_EXPAND_FILL
	if engine.get_setting("hd_textures") >= 0:
		_add_switch(left, "HD textures", "hd_textures")
		_explain(left, "Sharper walls, floors and skies.")
	_add_switch(left, "HD sprites", "hd_sprites")
	_explain(left, "Sharper monsters, items and weapons. Turn these off if the game slows down.")
	_add_switch(left, "Smooth motion (60 fps)", "smooth")
	_add_switch(left, "Wider view", "wide_view")
	var percent := func(value: int) -> String: return "%d%%" % value
	_add_option_slider(right, "Health and weapon panels", "hud_size", 60, 130, percent)
	_add_option_slider(right, "Text in terminals", "terminal_text", 100, 150, percent)
	_add_option(right, "Results after each level", "level_stats")
	_add_option(right, "Show frame rate", "show_fps")
	_add_word(page, Word.new("BACK", "back", 46), _leave_subpage)


func _build_controller() -> void:
	var page := _column(_content, 6)
	_heading(page, "Controller")
	var row := _row(page, 48)
	row.size_flags_vertical = SIZE_EXPAND_FILL
	var left := _column(row, 0)
	var right := _column(row, 8)
	for column: Control in [left, right]:
		column.size_flags_horizontal = SIZE_EXPAND_FILL
	for action: String in PadMap.ACTIONS:
		var line := MenuParts.Choice.new(PadMap.ACTIONS[action][0], pad.map.describe(action))
		line.pressed.connect(_catch_button.bind(action, line))
		left.add_child(line)
	var percent := func(value: int) -> String: return "%d%%" % value
	_explain(right, "To change a button, choose what it should do on the left. Then press the button.")
	_add_option_slider(right, "Look speed, compared to touch", "pad_speed", 20, 300, percent)
	_add_option_slider(right, "Dead zone of the sticks", "pad_dead_zone", 0, 50, percent)
	_explain(right, "Raise it if the view drifts by itself.")
	_add_option(right, "Vibration", "vibration")
	var end := _row(page, 36)
	_add_word(end, Word.new("BACK", "back", 46), _leave_subpage)
	_add_word(end, Word.new("RESET BUTTONS", "", 46), func() -> void:
		pad.map.reset()
		pad.map.save()
		open("controller"))


## Waits for a button to give to this action. Choosing the line again stops it.
func _catch_button(action: String, line: MenuParts.Choice) -> void:
	var waiting := line.words == PRESS_NOW
	pad.catching = Callable()
	for other: MenuParts.Choice in line.get_parent().get_children():
		other.say(pad.map.describe(PadMap.ACTIONS.keys()[other.get_index()]))
	if waiting:
		return
	line.say(PRESS_NOW)
	pad.catching = func(button: int) -> void:
		pad.map.assign(action, button)
		pad.map.save()
		var at := line.get_index()
		open("controller")
		_cursor = _content.find_children("*", "BaseButton", true, false).filter(
				func(item: Control) -> bool: return item is MenuParts.Choice)[at]


func _build_cheats() -> void:
	var page := _column(_content, 6)
	_heading(page, "Cheats")
	var column := _column(page, 4)
	column.size_flags_vertical = SIZE_EXPAND_FILL
	if engine.get_setting("can_cheat") > 0:
		var said := Label.new()
		for line: Array in CHEATS:
			_add_word(column, Word.new(line[0], "", 54), func() -> void:
				engine.menu_command("cheat", line[1])
				said.text = line[2])
		said.add_theme_color_override("font_color", MenuParts.PALE)
		said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(said)
	else:
		_text(column, "Shields, ammo, weapons and saving anywhere are here\nwhen you pause a game you are playing alone.").horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var levels := _add_option(column, "New games can start on any level", "all_levels")
		levels.custom_minimum_size.x = 640
		levels.size_flags_horizontal = SIZE_SHRINK_CENTER
	_add_word(page, Word.new("BACK", "back", 46), _leave_subpage)


func _open_subpage(page: String) -> void:
	touch.options.save()
	engine.menu_command("apply")
	open(page)


func _leave_subpage() -> void:
	touch.options.save()
	engine.menu_command("apply")
	open("settings")


func _explain(parent: Control, words: String) -> void:
	_text(parent, words, 19).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## A switch for one of the choices the engine does not keep.
func _add_option(parent: Control, text: String, option: String, words := "") -> MenuParts.Switch:
	var switch := MenuParts.Switch.new(text, touch.options.is_on(option))
	switch.toggled.connect(func(on: bool) -> void: touch.options.change(option, int(on)))
	parent.add_child(switch)
	if words:
		_explain(parent, words)
	return switch


func _add_option_slider(parent: Control, text: String, option: String, from: int, to: int, words: Callable) -> void:
	var slider := MenuParts.ValueSlider.new(text, from, to, 10, touch.options.value(option), words)
	slider.changed.connect(func(value: int) -> void: touch.options.change(option, value))
	parent.add_child(slider)


func _add_slider(parent: Control, text: String, setting: String, from: int, to: int, by: int, words: Callable) -> void:
	var slider := MenuParts.ValueSlider.new(text, from, to, by, engine.get_setting(setting), words)
	slider.changed.connect(func(value: int) -> void: engine.menu_command("set", setting, value))
	parent.add_child(slider)


func _add_switch(parent: Control, text: String, setting: String) -> void:
	var switch := MenuParts.Switch.new(text, engine.get_setting(setting) > 0)
	switch.toggled.connect(func(on: bool) -> void: engine.menu_command("set", setting, int(on)))
	parent.add_child(switch)


func _leave_settings() -> void:
	touch.options.save()
	engine.menu_command("apply")
	_home()


func _build_help() -> void:
	var page := _column(_content, 10)
	_heading(page, "Controls")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 12)
	page.add_child(grid)
	for line: Array in PAD_HELP if touch.pad_in_use else TOUCH_HELP if touch.enabled else KEYBOARD_HELP:
		_text(grid, line[0], 24, MenuParts.GREEN)
		var words := _text(grid, _name_buttons(line[1]), 22)
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		words.size_flags_horizontal = SIZE_EXPAND_FILL
	_add_word(page, Word.new("BACK", "back", 46), _home)


func _name_buttons(text: String) -> String:
	for action: String in PadMap.ACTIONS if pad else {}:
		text = text.replace("{%s}" % action, pad.map.describe(action))
	return text


func _build_about() -> void:
	var page := _column(_content, 14)
	_picture(page, "title", size.y * 0.14)
	var words := _text(page, ABOUT, 22)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.size_flags_vertical = SIZE_EXPAND_FILL
	words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_add_word(page, Word.new("BACK", "back", 46), _home)


func _build_pause() -> void:
	var page := _column(_content, 14)
	_add_word(page, Word.new("RESUME", "resume", 60), _command.bind("resume"))
	_add_word(page, Word.new("PREFERENCES", "preferences", 50), open.bind("settings"))
	if touch.enabled:
		_add_word(page, Word.new("REARRANGE", "rearrange", 50), touch.open_editor)
	_add_word(page, Word.new("HELP", "help", 50), open.bind("help"))
	_add_word(page, Word.new("MENU", "menu", 50), _ask_leave)


func _ask_leave() -> void:
	_ask("Leave this game?\nEverything since your last save will be lost." if engine.get_setting("unsaved") > 0
			else "Return to the main menu?", _command.bind("leave"))


# --- questions

func _ask(text: String, on_yes: Callable) -> void:
	_on_yes = on_yes
	_question = ColorRect.new()
	_question.color = Color(0, 0, 0, 0.97)
	_question.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_question)
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_question.add_child(middle)
	var column := _column(middle, 36)
	_text(column, text, 30).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := _row(column, 90)
	_add_word(row, Word.new("YES", "", 70), _answer.bind(true))
	_add_word(row, Word.new("NO", "", 70), _answer.bind(false))


func _answer(yes: bool) -> void:
	remove_child(_question)
	_question.queue_free()
	_question = null
	if yes:
		_on_yes.call()


# --- game controllers

func pad_move(way: Vector2i) -> void:
	var items := _items()
	if items.is_empty():
		return
	if not is_instance_valid(_cursor) or _cursor not in items:
		_cursor = items[0]
		return
	if _cursor is MenuParts.ValueSlider and way.x:
		_cursor.nudge(way.x)
		return
	var from := _cursor.get_global_rect()
	var best := INF
	var found: Control
	for item in items:
		var gap := item.get_global_rect().get_center() - from.get_center()
		var ahead := gap.dot(way)
		var aside := absf(gap.dot(Vector2(way.y, way.x)))
		if item != _cursor and ahead > 8.0 and ahead + aside * 2.0 < best:
			best = ahead + aside * 2.0
			found = item
	if not found:
		return
	_cursor = found
	if found is MenuParts.SaveRow:
		found.button_pressed = true
		_chosen = found
		(found.get_parent().get_parent() as ScrollContainer).ensure_control_visible(found)


func pad_press() -> void:
	if not is_instance_valid(_cursor) or _cursor not in _items():
		pad_move(Vector2i.DOWN)
	elif _cursor is MenuParts.Switch:
		_cursor.button_pressed = not _cursor.button_pressed
	elif _cursor is MenuParts.SaveRow:
		_command("load", _chosen.save.path)
	elif _cursor is BaseButton:
		_cursor.pressed.emit()


func _place_marker() -> void:
	var shown := touch.pad_in_use and visible
	if shown and (not is_instance_valid(_cursor) or not _cursor.is_visible_in_tree()):
		var items := _items()
		_cursor = null if items.is_empty() else items[0]
	_marker.visible = shown and is_instance_valid(_cursor)
	if _marker.visible:
		move_child(_marker, -1)
		_marker.position = _cursor.global_position - global_position
		_marker.size = _cursor.size


# --- for tests

func _items() -> Array[Control]:
	var items: Array[Control] = []
	for item: Control in (_question if _question else self as Control).find_children("*", "Control", true, false):
		if item.is_visible_in_tree() and "label" in item:
			items.append(item)
	return items


func spots(label: String) -> Array[Vector2]:
	var found: Array[Vector2] = []
	for item in _items():
		if item.label == label:
			found.append(item.get_global_rect().get_center())
	return found


## Prints what is on the page, and complains when things overlap or stick out.
func describe() -> void:
	var items := _items()
	print("PAGE %s visible %s: %s" % [_page, visible, ", ".join(items.map(func(item: Control) -> String: return item.label))])
	var screen := Rect2(Vector2.ZERO, size).grow(1)
	for item in items:
		if item is MenuParts.SaveRow:
			continue
		if not screen.encloses(item.get_global_rect()):
			printerr("ERROR: %s sticks out: %s" % [item.label, item.get_global_rect()])
		for other in items:
			if other != item and other is not MenuParts.SaveRow and item.get_global_rect().grow(-1).intersects(other.get_global_rect()):
				printerr("ERROR: %s overlaps %s" % [item.label, other.label])
