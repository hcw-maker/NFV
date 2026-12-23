extends CanvasLayer
## Hologram upgrade panel. Mouse, keyboard (W/S + Enter) or gamepad.

const Up = preload("res://scripts/upgrades.gd")
var garage: Node3D
var _panel: PanelContainer
var _coins: Label
var _msg: Label
var _rows := {}

func _ready() -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.03, 0.14, 0.86)
	sb.border_color = Color("25e2ff")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(26)
	sb.shadow_color = Color(0.15, 0.88, 1.0, 0.18)
	sb.shadow_size = 18
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(_text("HYPERPARK", 46, Color("ff7ac4")))
	_coins = _text("", 30, Color("ffd45e"))
	box.add_child(_coins)
	for k in Up.ORDER:
		box.add_child(_row(k))
	_msg = _text("W/S choose    ENTER buy    ESC drive out", 19, Color(1, 1, 1, 0.8))
	box.add_child(_msg)
	var out := _button()
	out.custom_minimum_size.y = 56
	out.text = "DRIVE OUT"
	out.pressed.connect(func() -> void: garage.close())
	box.add_child(out)
	refresh()
	_rows[Up.ORDER[0]].button.grab_focus()
	_panel = panel
	_layout()
	get_viewport().size_changed.connect(_layout)

## Wide windows: panel on the right, car on the left. Tall ones: panel below the car.
func _layout() -> void:
	var view := _panel.get_viewport_rect().size
	_panel.reset_size()
	var s := _panel.get_combined_minimum_size()
	if view.x > view.y * 1.25:
		_panel.position = Vector2(view.x - s.x - 40.0, (view.y - s.y) * 0.5)
	else:
		_panel.position = Vector2((view.x - s.x) * 0.5, view.y - s.y - 50.0)

func fits() -> bool:
	return _panel.get_viewport_rect().encloses(_panel.get_global_rect())

func _text(t: String, size: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", c)
	return l

func _button() -> Button:
	var b := Button.new()
	b.add_theme_font_size_override("font_size", 24)
	for state: Array in [["normal", 0.10, 0.25], ["hover", 0.22, 0.7], ["focus", 0.0, 1.0], ["pressed", 0.4, 1.0]]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color(0.15, 0.88, 1.0, state[1])
		s.border_color = Color(0.15, 0.88, 1.0, state[2])
		s.set_border_width_all(2)
		s.set_corner_radius_all(6)
		b.add_theme_stylebox_override(state[0], s)
	b.mouse_entered.connect(b.grab_focus)
	return b

func _row(k: String) -> Button:
	var b := _button()
	b.custom_minimum_size = Vector2(620, 84)
	b.pressed.connect(func() -> void: _buy(k))
	var title := _text(Up.INFO[k][0], 26, Color.WHITE)
	title.position = Vector2(18, 8)
	var desc := _text(Up.INFO[k][1], 18, Color(1, 1, 1, 0.75))
	desc.position = Vector2(18, 46)
	var pips := HBoxContainer.new()
	pips.position = Vector2(190, 20)
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips.add_theme_constant_override("separation", 6)
	for i in Up.MAX_LEVEL:
		var p := ColorRect.new()
		p.custom_minimum_size = Vector2(26, 10)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(p)
	var price := _text("", 26, Color("ffd45e"))
	var stat := _text("", 18, Color("8df3ff"))
	for pair: Array in [[price, 8.0], [stat, 46.0]]:
		var l: Label = pair[0]
		l.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		l.offset_right = -18
		l.offset_left = -18
		l.offset_top = pair[1]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for n: Control in [title, desc, pips, price, stat]:
		b.add_child(n)
	_rows[k] = {"button": b, "pips": pips, "price": price, "stat": stat}
	return b

func refresh() -> void:
	var coins: int = garage.score.coins
	_coins.text = "INFINITE COINS" if garage.score.infinite else "%d COINS" % coins
	for k: String in _rows:
		var l: int = garage.car.levels[k]
		var r: Dictionary = _rows[k]
		for i in Up.MAX_LEVEL:
			r.pips.get_child(i).color = Color("25e2ff") if i < l else Color(1, 1, 1, 0.16)
		var c: int = Up.cost(l)
		r.price.text = "MAXED" if c < 0 else "%d coins" % c
		r.price.add_theme_color_override("font_color", Color("3dffa8") if c < 0 else (Color("ffd45e") if coins >= c or garage.score.infinite else Color("ff6b7d")))
		var next: Dictionary = garage.car.levels.duplicate()
		next[k] = mini(l + 1, Up.MAX_LEVEL)
		var now: String = Up.describe(k, garage.car.levels)
		r.stat.text = now if c < 0 else "%s  >  %s" % [now, Up.describe(k, next)]

func _buy(k: String) -> void:
	var price: int = Up.cost(garage.car.levels[k])
	if garage.buy(k):
		_msg.text = "%s upgraded!" % Up.INFO[k][0]
		_msg.add_theme_color_override("font_color", Color("3dffa8"))
	elif garage.borrowed:
		_msg.text = "This is a stolen car. Bring your own."
		_msg.add_theme_color_override("font_color", Color("ff6b7d"))
	elif price < 0:
		_msg.text = "%s is already maxed out" % Up.INFO[k][0]
	else:
		_msg.text = "You need %d more coins. Go do something stupid." % (price - garage.score.coins)
		_msg.add_theme_color_override("font_color", Color("ff6b7d"))
	refresh()
