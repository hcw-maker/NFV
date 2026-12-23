extends CanvasLayer
## F1: a drawn keyboard with every control on it. Shows the plane layout in 1917.
var plane := false
var on_foot := false
var _c: Control
const ROWS: Array[Array] = [
	[["ESC", 1.0], ["F1", 1.0], ["1", 1.0], ["2", 1.0], ["3", 1.0], ["4", 1.0], ["5", 1.0], ["6", 1.0]],
	[["", 0.5], ["Q", 1.0], ["W", 1.0], ["E", 1.0], ["R", 1.0], ["T", 1.0], ["Y", 1.0], ["U", 1.0], ["I", 1.0], ["O", 1.0], ["P", 1.0]],
	[["", 0.75], ["A", 1.0], ["S", 1.0], ["D", 1.0], ["F", 1.0], ["G", 1.0], ["H", 1.0], ["J", 1.0], ["K", 1.0], ["L", 1.0]],
	[["SHIFT", 1.25], ["Z", 1.0], ["X", 1.0], ["C", 1.0], ["V", 1.0], ["B", 1.0], ["N", 1.0], ["M", 1.0]],
	[["CTRL", 1.5], ["", 0.75], ["SPACE", 5.5]]]
const DRIVE := Color("25e2ff")
const TRICK := Color("ff7ac4")
const ACTION := Color("ffd45e")
const MENU := Color("9a8cff")
const CAR := {
	"W": ["gas", DRIVE, "nose down"], "S": ["brake", DRIVE, "nose up"], "A": ["left", DRIVE, "spin"], "D": ["right", DRIVE, "spin"],
	"Q": ["", TRICK, "roll left"], "E": ["get out", ACTION, "roll right"], "SPACE": ["handbrake / drift", DRIVE], "SHIFT": ["boost", DRIVE],
	"F": ["hop", ACTION], "H": ["honk", ACTION], "B": ["NUKE", TRICK], "R": ["reset car", ACTION], "P": ["free play", MENU], "N": ["2 players", MENU], "M": ["inf. money", MENU],
	"ESC": ["pause", MENU], "F1": ["this", MENU], "1": ["strip*", MENU], "2": ["loop*", MENU], "3": ["ramp*", MENU], "4": ["roof*", MENU], "5": ["plane*", MENU], "6": ["city*", MENU]}
const FOOT := {
	"W": ["walk", DRIVE], "S": ["back", DRIVE], "A": ["turn", DRIVE], "D": ["turn", DRIVE], "SHIFT": ["run", DRIVE], "SPACE": ["jump", DRIVE],
	"E": ["get in/steal", ACTION], "B": ["NUKE", TRICK], "N": ["2 players", MENU], "ESC": ["pause", MENU], "F1": ["this", MENU]}
const PLANE := {
	"W": ["nose down", DRIVE], "S": ["pull up", DRIVE], "A": ["roll left", DRIVE], "D": ["roll right", DRIVE], "Q": ["rudder L", DRIVE], "E": ["rudder R", DRIVE, "climb out"],
	"SHIFT": ["throttle +", DRIVE], "CTRL": ["throttle -", DRIVE], "SPACE": ["fire guns  (short bursts!)", ACTION], "R": ["clear jam", ACTION], "V": ["cockpit", ACTION],
	"T": ["AIMBOT", TRICK], "G": ["AUTOPILOT", TRICK], "B": ["NUKE", TRICK], "N": ["2 players", MENU], "ESC": ["pause", MENU], "F1": ["this", MENU]}

func _ready() -> void:
	layer = 30
	_c = Control.new()
	_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	_c.draw.connect(_draw_all)
	add_child(_c)

func _draw_all() -> void:
	var view := _c.get_viewport_rect().size
	var font := ThemeDB.fallback_font
	_c.draw_rect(Rect2(Vector2.ZERO, view), Color(0.04, 0.02, 0.1, 0.9))
	var u := minf(view.x * 0.94 / 10.6, 132.0)
	var keys: Dictionary = PLANE if plane else (FOOT if on_foot else CAR)
	var top := view.y * 0.5 - u * 3.9
	var left := (view.x - u * 10.5) * 0.5
	var title := "FLYING, 1917" if plane else ("ON FOOT" if on_foot else "DRIVING")
	_c.draw_string(font, Vector2(left, top - u * 0.35), title, HORIZONTAL_ALIGNMENT_LEFT, -1, int(u * 0.42), Color.WHITE)
	_c.draw_string(font, Vector2(left, top - u * 0.35), "F1 or ESC closes", HORIZONTAL_ALIGNMENT_RIGHT, u * 10.5, int(u * 0.2), Color(1, 1, 1, 0.7))
	var y := top
	for row in ROWS:
		var x := left
		for k: Array in row:
			var w: float = k[1] * u
			if k[0] != "":
				_key(font, Rect2(x + 3, y + 3, w - 6, u - 6), k[0], keys.get(k[0], []), u)
			x += w
		y += u
	y += u * 0.3
	if plane:
		_draw_plane(font, Vector2(view.x * 0.5, y + u * 1.25), u)
	elif not on_foot:
		var fs := int(u * 0.2)
		_c.draw_string(font, Vector2(left, y + u * 0.2), "Pink labels work in the AIR: that is how you flip, spin and roll.", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, TRICK)
		_c.draw_string(font, Vector2(left, y + u * 0.55), "Land tricks to build a combo. Stop on the glowing pad under the pink beam to upgrade.", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		_c.draw_string(font, Vector2(left, y + u * 0.9), "* free play only", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, MENU)

func _key(font: Font, r: Rect2, cap: String, info: Array, u: float) -> void:
	var used := not info.is_empty()
	var c: Color = info[1] if used else Color(1, 1, 1, 0.16)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(c, 0.2) if used else Color(1, 1, 1, 0.03)
	sb.border_color = c
	sb.set_border_width_all(2 if used else 1)
	sb.set_corner_radius_all(int(u * 0.1))
	_c.draw_style_box(sb, r)
	_c.draw_string(font, r.position + Vector2(u * 0.09, u * 0.3), cap, HORIZONTAL_ALIGNMENT_LEFT, -1, int(u * 0.25), Color.WHITE if used else Color(1, 1, 1, 0.3))
	if not used:
		return
	_fit(font, r, info[0], u * 0.56, c, u)
	if info.size() > 2:
		_fit(font, r, info[2], u * 0.8, TRICK, u)

## Shrinks a label until it fits its key.
func _fit(font: Font, r: Rect2, text: String, dy: float, c: Color, u: float) -> void:
	var fs := int(u * 0.2)
	while fs > 7 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > r.size.x - 8:
		fs -= 1
	_c.draw_string(font, r.position + Vector2(4, dy), text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8, fs, c.lightened(0.35))

func _draw_plane(font: Font, o: Vector2, u: float) -> void:
	var ink := Color("e6dcc3")
	for part: Rect2 in [Rect2(-0.13, -0.8, 0.26, 1.7), Rect2(-1.7, -0.5, 3.4, 0.36), Rect2(-0.55, 0.7, 1.1, 0.24), Rect2(-0.5, -0.92, 1.0, 0.05)]:
		_c.draw_rect(Rect2(o + part.position * u, part.size * u), ink, false, 2.0)
	var fs := int(u * 0.2)
	for s: float in [-1.0, 1.0]:
		_c.draw_arc(o + Vector2(s * 1.95, -0.3) * u, u * 0.22, -PI * 0.5, PI * 0.5 if s > 0 else -PI * 1.5, 16, DRIVE, 3.0)
		_c.draw_string(font, o + Vector2(s * 2.75 - 0.6, -0.25) * u, "A roll" if s < 0 else "D roll", HORIZONTAL_ALIGNMENT_CENTER, u * 1.2, fs, DRIVE)
		_c.draw_string(font, o + Vector2(s * 1.25 - 0.6, 0.88) * u, "Q rudder" if s < 0 else "E rudder", HORIZONTAL_ALIGNMENT_CENTER, u * 1.2, fs, DRIVE)
	_c.draw_string(font, o + Vector2(0.65, -0.82) * u, "W nose down, S pull up", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, DRIVE)
	_c.draw_string(font, o + Vector2(-4.5, 1.35) * u, "Take off: hold SHIFT, then S at 60 mph.   Land gently at the aerodrome to repair and rearm.", HORIZONTAL_ALIGNMENT_CENTER, u * 9.0, fs, Color.WHITE)
