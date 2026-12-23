class_name TouchOptions
extends RefCounted
## The player's choices for the controls and other things the engine does not
## keep. The optional aids start off.

const DEFAULT_PATH := "user://touch.cfg"
const SECTION := "touch"
const DEFAULTS := {
	"tap_fire": 0,
	"high_taps": 0,
	"lift_use": 0,
	"auto_fire": 0,
	"tilt": 0,
	"tilt_speed": 100, # percent; at 100 the view turns exactly as far as the phone
	"look_up": 100, # percent of the look speed, for looking up and down
	"show_fps": 0,
	"vibration": 1,
	"button_opacity": 100, # percent
	"hud_size": 100, # percent
	"terminal_text": 100, # percent
	"level_stats": 1, # show how a level went
	"pad_speed": 100, # percent of the look speed, for the controller's stick
	"pad_dead_zone": 20, # percent; how far a stick moves before it does something
	"all_levels": 0, # offer every level for a new game, not just those reached
}

var path := DEFAULT_PATH
var _values := DEFAULTS.duplicate()


func load_saved() -> void:
	_values = DEFAULTS.duplicate()
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return
	for id: String in DEFAULTS:
		var value: Variant = config.get_value(SECTION, id, DEFAULTS[id])
		if value is int:
			_values[id] = clampi(value, 0, 300)


func value(id: String) -> int:
	return _values[id]


func is_on(id: String) -> bool:
	return _values[id] > 0


func change(id: String, to: int) -> void:
	_values[id] = to


func save() -> bool:
	var config := ConfigFile.new()
	for id: String in _values:
		config.set_value(SECTION, id, _values[id])
	return config.save(path) == OK
