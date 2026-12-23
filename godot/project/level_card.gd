class_name LevelCard
extends Control
## How the player did on the level just finished. Shown for a while as the next
## one starts, or over the ending. Touches go through it.

const STAYS := 8.0 # seconds
const FADES := 1.0

var engine: AlephOneEngine
var options: TouchOptions
var _serial := 0
var _waiting := false
var _left := 0.0
var _title := ""
var _lines := []


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


func _process(delta: float) -> void:
	if visible:
		_left -= delta
		modulate.a = clampf(_left / FADES, 0.0, 1.0)
		if _left <= 0.0 or engine.get_menu() != AlephOneEngine.MENU_NONE:
			hide()
	var stats: Dictionary = engine.get_level_stats()
	if stats.serial != _serial:
		_serial = stats.serial
		_waiting = options.is_on("level_stats")
		_write(stats)
	if _waiting and (stats.last or engine.get_state() == AlephOneEngine.STATE_PLAYING):
		_waiting = false
		_left = STAYS + FADES
		modulate.a = 1.0
		show()
		queue_redraw()
		print(describe())


func _write(stats: Dictionary) -> void:
	_title = stats.name
	_lines = []
	if stats.seconds >= 0:
		_lines.append(["Time", clock(stats.seconds)])
		_lines.append(["Kills", str(stats.kills)])
	if stats.civilians > 0:
		_lines.append(["BOBs alive", "%d of %d" % [stats.civilians_alive, stats.civilians]])
	if stats.secrets > 0:
		_lines.append(["Secret doors", "%d of %d" % [stats.secrets_found, stats.secrets]])
	_lines.append(["Explored", "%d%%" % stats.explored])


static func clock(seconds: int) -> String:
	if seconds >= 3600:
		return "%d:%02d:%02d" % [seconds / 3600, seconds / 60 % 60, seconds % 60]
	return "%d:%02d" % [seconds / 60, seconds % 60]


func describe() -> String:
	return "LEVEL %s: %s" % [_title, ", ".join(_lines.map(func(line: Array) -> String: return "%s %s" % line))]


func _draw() -> void:
	var font := get_theme_default_font()
	var extent := Vector2(400, 84 + _lines.size() * 32)
	var box := Rect2(Vector2((size.x - extent.x) * 0.5, size.y * 0.1), extent)
	draw_rect(box, Color(0, 0.02, 0.05, 0.8))
	draw_rect(box, Color(0.25, 0.75, 1.0, 0.8), false, 2.0)
	draw_string(font, box.position + Vector2(20, 32), "LEVEL FINISHED", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.25, 0.75, 1.0))
	draw_string(font, box.position + Vector2(20, 60), _title, HORIZONTAL_ALIGNMENT_LEFT, extent.x - 40, 25, Color(0, 1, 0.05))
	for i in _lines.size():
		var at := box.position + Vector2(20, 92 + i * 32)
		draw_string(font, at, _lines[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.75, 0.95, 0.8))
		draw_string(font, at, _lines[i][1], HORIZONTAL_ALIGNMENT_RIGHT, extent.x - 40, 22, Color.WHITE)
