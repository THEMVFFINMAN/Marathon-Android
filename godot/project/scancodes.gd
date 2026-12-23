class_name Scancodes
## Maps Godot physical keys to the SDL scancodes Aleph One expects.

const W := 26
const A := 4
const S := 22
const D := 7
const F := 9
const R := 21
const M := 16
const TAB := 43
const SPACE := 44
const ESCAPE := 41
const ENTER := 40
const RIGHT := 79
const LEFT := 80
const DOWN := 81
const UP := 82
const EQUALS := 46
const MINUS := 45
const LEFT_SHIFT := 225

const SPECIAL := {
	KEY_ENTER: 40, KEY_ESCAPE: 41, KEY_BACKSPACE: 42, KEY_TAB: 43, KEY_SPACE: 44,
	KEY_MINUS: 45, KEY_EQUAL: 46, KEY_BRACKETLEFT: 47, KEY_BRACKETRIGHT: 48,
	KEY_BACKSLASH: 49, KEY_SEMICOLON: 51, KEY_APOSTROPHE: 52, KEY_QUOTELEFT: 53,
	KEY_COMMA: 54, KEY_PERIOD: 55, KEY_SLASH: 56, KEY_CAPSLOCK: 57,
	KEY_INSERT: 73, KEY_HOME: 74, KEY_PAGEUP: 75, KEY_DELETE: 76, KEY_END: 77,
	KEY_PAGEDOWN: 78, KEY_RIGHT: 79, KEY_LEFT: 80, KEY_DOWN: 81, KEY_UP: 82,
	KEY_KP_DIVIDE: 84, KEY_KP_MULTIPLY: 85, KEY_KP_SUBTRACT: 86, KEY_KP_ADD: 87,
	KEY_KP_ENTER: 88, KEY_KP_0: 98, KEY_KP_PERIOD: 99,
}


static func from_event(event: InputEventKey) -> int:
	var key := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	var right := event.location == KEY_LOCATION_RIGHT
	match key:
		KEY_CTRL: return 228 if right else 224
		KEY_SHIFT: return 229 if right else 225
		KEY_ALT: return 230 if right else 226
	if key >= KEY_A and key <= KEY_Z:
		return 4 + key - KEY_A
	if key >= KEY_1 and key <= KEY_9:
		return 30 + key - KEY_1
	if key == KEY_0:
		return 39
	if key >= KEY_F1 and key <= KEY_F12:
		return 58 + key - KEY_F1
	if key >= KEY_KP_1 and key <= KEY_KP_9:
		return 89 + key - KEY_KP_1
	return SPECIAL.get(key, 0)
