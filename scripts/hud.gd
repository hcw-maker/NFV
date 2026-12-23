extends CanvasLayer
var car: RigidBody3D
var score: Node
var _speed: Label
var _combo: Label
var _bank: Label
var _total: Label
var _timer: ColorRect
var _boost: ColorRect
var _feed: VBoxContainer
var _help: Label
var garage: Node3D
var cam: Camera3D
var _marker: Label
var prompt: Label

func _ready() -> void:
	_total = _label(34, Color("ffffff"), Control.PRESET_TOP_LEFT, Vector2(40, 28))
	_combo = _label(54, Color("ffd45e"), Control.PRESET_CENTER_TOP, Vector2(-400, 34), 800)
	_timer = _bar(Color("ff2fa0"), Control.PRESET_CENTER_TOP, Vector2(-150, 112), Vector2(300, 6))
	_bank = _label(40, Color("3dffa8"), Control.PRESET_CENTER_TOP, Vector2(-400, 126), 800)
	_bank.modulate.a = 0.0
	_speed = _label(84, Color("ffffff"), Control.PRESET_BOTTOM_RIGHT, Vector2(-440, -170), 400)
	_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var back := _bar(Color(0, 0, 0, 0.45), Control.PRESET_BOTTOM_RIGHT, Vector2(-340, -52), Vector2(300, 14))
	_boost = _bar(Color("25e2ff"), Control.PRESET_BOTTOM_RIGHT, Vector2(-340, -52), Vector2(300, 14))
	back.name = "BoostBack"
	_feed = VBoxContainer.new()
	add_child(_feed)
	_feed.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	_feed.position = Vector2(40, 330)
	_help = _label(20, Color(1, 1, 1, 0.85), Control.PRESET_BOTTOM_LEFT, Vector2(40, -170))
	_help.text = "WASD drive   SPACE handbrake/drift   SHIFT boost\nIN THE AIR:  W/S flip   A/D spin   Q/E roll\nE get out   F hop (needs Hop Jets)   H honk   R reset   N multiplayer   M infinite money   F1 hide help   ESC pause"
	prompt = _label(30, Color("ffffff"), Control.PRESET_CENTER_BOTTOM, Vector2(-400, -250), 800)
	_marker = _label(22, Color("8df3ff"), Control.PRESET_TOP_LEFT, Vector2.ZERO)
	score.trick.connect(_on_trick)
	score.banked.connect(func(p: int, c: int) -> void: _flash("BANKED %s   +%d COINS" % [_fmt(p), c], Color("3dffa8")))
	score.busted.connect(func(l: int, k: int) -> void: _flash("WRECKED!  LOST %s   KEPT %s" % [_fmt(l), _fmt(k)], Color("ff4055")))

func _label(size: int, c: Color, preset: int, off: Vector2, width := 0.0) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Orbitron", "Montserrat", "Inter", "Noto Sans", "sans-serif"])
	f.font_weight = 800
	f.font_italic = true
	ls.font = f
	ls.font_size = size
	ls.font_color = c
	ls.outline_size = int(size * 0.22)
	ls.outline_color = Color("1c0f33")
	l.label_settings = ls
	add_child(l)
	l.set_anchors_preset(preset)
	l.offset_left = off.x
	l.offset_top = off.y
	if width > 0.0:
		l.offset_right = off.x + width
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _bar(c: Color, preset: int, off: Vector2, size: Vector2) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	add_child(r)
	r.set_anchors_preset(preset)
	r.offset_left = off.x
	r.offset_top = off.y
	r.offset_right = off.x + size.x
	r.offset_bottom = off.y + size.y
	return r

func _fmt(n: int) -> String:
	var s := str(n)
	var i := s.length() - 3
	while i > 0:
		s = s.insert(i, ",")
		i -= 3
	return s

func _on_trick(text: String, points: int, big: bool) -> void:
	var l := _label(38 if big else 26, Color("ff7ac4") if big else Color("ffffff"), Control.PRESET_TOP_LEFT, Vector2.ZERO)
	l.text = "%s  +%s" % [text, _fmt(points)]
	remove_child(l)
	_feed.add_child(l)
	_feed.move_child(l, 0)
	if _feed.get_child_count() > 7:
		_feed.get_child(7).queue_free()
	var tw := l.create_tween()
	tw.tween_interval(2.2)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)

func _flash(text: String, c: Color) -> void:
	_bank.text = text
	_bank.label_settings.font_color = c
	_bank.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.4)
	tw.tween_property(_bank, "modulate:a", 0.0, 0.5)

## Keeps the garage findable: a tag over it, or pinned to the screen edge.
func _mark_garage() -> void:
	var target := garage.global_position + Vector3.UP * 30.0
	var dist := car.global_position.distance_to(garage.global_position)
	_marker.visible = dist > 45.0
	if not _marker.visible:
		return
	_marker.text = "GARAGE %dm" % int(dist)
	var view := get_viewport().get_visible_rect().size
	var p := cam.unproject_position(target)
	if cam.is_position_behind(target):
		p = Vector2(0.0 if cam.to_local(target).x < 0.0 else view.x, view.y * 0.45)
	_marker.position = Vector2(clampf(p.x - _marker.size.x * 0.5, 20.0, view.x - _marker.size.x - 20.0), clampf(p.y, 200.0, view.y * 0.6))

func _process(_dt: float) -> void:
	if Input.is_action_just_pressed("toggle_help"):
		_help.visible = not _help.visible
	_mark_garage()
	_speed.text = "%d km/h" % int(car.linear_velocity.length() * 3.6)
	_total.text = "SCORE %s\nCOINS %s" % [_fmt(score.total), "INFINITE" if score.infinite else _fmt(score.coins)]
	_combo.visible = score.combo > 0
	_timer.visible = score.combo > 0
	_combo.text = "%s  x%d" % [_fmt(score.combo), score.mult]
	_timer.offset_right = _timer.offset_left + 300.0 * clampf(score.timer / score.COMBO_TIME, 0.0, 1.0)
	_boost.offset_right = _boost.offset_left + 300.0 * car.boost
