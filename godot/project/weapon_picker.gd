class_name WeaponPicker
extends Control
## All the player's weapons side by side, to pick one instead of cycling. Opened
## by holding NEXT or PREV. A finger can slide onto a weapon and let go, or let
## go of the button first and then tap one.

const HOLD_TIME := 0.3 # seconds until holding the button opens it
const STAYS := 4.0 # seconds it waits for a tap
const NAMES := { # by Marathon's own numbers
	0: "FISTS", 1: "MAGNUM", 2: "FUSION PISTOL", 3: "ASSAULT RIFLE", 4: "SPNKR", 5: "FLAME THROWER",
	6: "ALIEN WEAPON", 7: "SHOTGUN", 9: "SUBMACHINE GUN",
}
const GAP := 10.0

var engine: AlephOneEngine
var _weapons := []
var _at := -1 # the marked one, or -1
var _left := 0.0
var slid := false # a finger has been on one of the weapons


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()


func open() -> void:
	_weapons = engine.get_weapons()
	if _weapons.size() < 2:
		return
	_at = _weapons.find_custom(func(weapon: Dictionary) -> bool: return weapon.chosen)
	_left = STAYS
	slid = false
	show()
	queue_redraw()


func close() -> void:
	hide()
	_weapons = []


func _process(delta: float) -> void:
	if visible:
		_left -= delta
		if _left <= 0.0 or engine.get_state() != AlephOneEngine.STATE_PLAYING:
			close()


## Marks what is under the finger. Says whether there is anything.
func point(at: Vector2) -> bool:
	_left = STAYS
	for i in _weapons.size():
		if _box(i).grow(GAP * 0.5).has_point(at):
			slid = true
			_mark(i)
			return true
	return false


func step(by: int) -> void:
	_left = STAYS
	_mark(posmod(_at + by, _weapons.size()) if _at >= 0 else 0)


func _mark(index: int) -> void:
	if index != _at:
		_at = index
		queue_redraw()


## Takes up the marked weapon.
func choose() -> void:
	if _at >= 0 and _at < _weapons.size():
		engine.choose_weapon(_weapons[_at].place)
	close()


func _box(index: int) -> Rect2:
	var count := _weapons.size()
	var width := minf(170.0, (size.x * 0.94 + GAP) / count - GAP)
	var extent := Vector2(width, minf(width * 0.8, 120.0))
	var left := (size.x - count * (width + GAP) + GAP) * 0.5
	return Rect2(Vector2(left + index * (width + GAP), size.y * 0.42 - extent.y * 0.5), extent)


## For automated checks.
func describe() -> String:
	return "PICKER %s" % (", ".join(range(_weapons.size()).map(func(i: int) -> String:
		return "%s%s %d at %.0v" % ["*" if i == _at else "", NAMES.get(_weapons[i].type, "?"),
				_weapons[i].rounds, _box(i).get_center()])) if visible else "closed")


func _draw() -> void:
	var font := get_theme_default_font()
	for i in _weapons.size():
		var box := _box(i)
		var marked := i == _at
		draw_rect(box, Color(0.05, 0.4, 0.15, 0.9) if marked else Color(0, 0, 0, 0.75))
		draw_rect(box, Color(0.4, 1, 0.5, 1.0 if marked else 0.5), false, 3.0 if marked else 2.0)
		var words: PackedStringArray = NAMES.get(_weapons[i].type, "WEAPON %d" % _weapons[i].type).split(" ")
		var points := int(minf(22.0, box.size.x * 0.15))
		var line := points * 1.2
		var y := box.position.y + points * 1.5
		for word in words:
			draw_string(font, Vector2(box.position.x, y), word, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, points, Color(0.8, 1, 0.85))
			y += line
		if _weapons[i].rounds >= 0:
			draw_string(font, Vector2(box.position.x, box.end.y - points * 0.6), str(_weapons[i].rounds),
					HORIZONTAL_ALIGNMENT_CENTER, box.size.x, points, Color(1, 0.85, 0.3))
