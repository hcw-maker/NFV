extends CanvasLayer
var front: Node3D
var _film: ShaderMaterial
var _marks: Control
var _status: Label
var _orders: Label
var _note: Label
var _card: ColorRect
var _card_text: Label
var _black: Tween
var _note_time := 0.0

func _ready() -> void:
	layer = 5
	var film := ColorRect.new()
	film.set_anchors_preset(Control.PRESET_FULL_RECT)
	_film = ShaderMaterial.new()
	_film.shader = preload("res://shaders/film.gdshader")
	film.material = _film
	add_child(film)
	_marks = Control.new()
	_marks.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	_orders = _label(26, Control.PRESET_TOP_LEFT, 40, 30, HORIZONTAL_ALIGNMENT_LEFT)
	_status = _label(24, Control.PRESET_BOTTOM_LEFT, 40, -301, HORIZONTAL_ALIGNMENT_LEFT)
	_note = _label(32, Control.PRESET_CENTER_TOP, -500, 170, HORIZONTAL_ALIGNMENT_CENTER, 1000)
	_card = ColorRect.new()
	_card.color = Color(0.02, 0.018, 0.015)
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_card)
	_card_text = _label(34, Control.PRESET_FULL_RECT, 0, 0, HORIZONTAL_ALIGNMENT_CENTER)
	_card_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_text.reparent(_card, false)
	_card_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _label(size: int, preset: int, x: float, y: float, align: HorizontalAlignment, width := 0.0) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Courier Prime", "Liberation Mono", "Noto Sans Mono", "monospace"])
	f.font_weight = 700
	ls.font = f
	ls.font_size = size
	ls.line_spacing = 8
	ls.font_color = Color("e6dcc3")
	ls.shadow_color = Color(0, 0, 0, 0.8)
	ls.shadow_offset = Vector2(2, 2)
	l.label_settings = ls
	l.horizontal_alignment = align
	add_child(l)
	l.set_anchors_preset(preset)
	if preset != Control.PRESET_FULL_RECT:
		l.offset_left = x
		l.offset_top = y
		if width > 0.0:
			l.offset_right = x + width
	return l

func card(text: String, hold: float) -> void:
	_card_text.text = text
	_card.visible = true
	_card.modulate.a = 1.0
	if _black:
		_black.kill()
	if hold > 0.0:
		_black = create_tween()
		_black.tween_interval(hold)
		_black.tween_property(_card, "modulate:a", 0.0, 1.6)
		_black.tween_callback(func() -> void: _card.visible = false)

func note(text: String, t := 3.5) -> void:
	_note.text = text
	_note_time = t

func _process(dt: float) -> void:
	var p: Node3D = front.player
	_note_time -= dt
	_note.modulate.a = clampf(_note_time, 0.0, 1.0)
	# wounds close the picture in, beating with the pulse
	var pulse := pow(maxf(0.0, sin(Time.get_ticks_msec() * 0.007)), 6.0) * 0.25
	var faint: float = (1.0 - p.blood) * 0.9 + (0.25 + pulse if p.wounds > 0 else 0.0)
	_film.set_shader_parameter("hurt", clampf(front.pain + faint, 0.0, 1.0))
	_film.set_shader_parameter("oil", front.oil)
	_orders.text = front.orders()
	var guns := "%d rounds%s" % [p.ammo, "  HOT" if p.heat > 0.7 else ""]
	if p.jam_left > 0:
		guns = "JAMMED - hammer R (%d)" % p.jam_left
	elif p.ammo <= 0:
		guns = "EMPTY"
	var bad: Array[String] = []
	if p.engine < 0.8:
		bad.append("ENGINE HIT" if p.running() else "ENGINE DEAD")
	if p.leak > 0.0:
		bad.append("FUEL LEAKING")
	if p.cables < 0.95:
		bad.append("CONTROL CABLES CUT")
	if p.wounds > 0:
		bad.append("YOU ARE BLEEDING")
	_status.text = "AIRSPEED %3d mph%s\nALTITUDE %4d ft\nTHROTTLE %3d%%   FUEL %3d%%\nAIRFRAME %3d%%\nGUNS %s\n%s" % [
		int(p.speed * 2.24), "  STALL" if p.stalled and not p.landed else "", int(front.altitude() * 3.28), int(p.throttle * 100), int(ceil(p.fuel * 100)), int(p.hp), guns, "   ".join(bad)]
	_status.text += "\nT aimbot %s   G autopilot %s" % ["ON" if front.aimbot else "off", "ON" if front.autopilot else "off"]
	_status.text += "\nB nuke %s" % ("READY" if front.nukes > 0 else "gone, land for another")
	_marks.queue_redraw()

func _draw_marks() -> void:
	var cam: Camera3D = front.cam
	var view := _marks.get_viewport_rect().size
	var ink := Color(0.9, 0.86, 0.76, 0.75)
	var p: Node3D = front.player
	if front.dead or not cam.is_inside_tree():
		return
	var aim: Vector3 = p.global_position - p.global_basis.z * 160.0
	if not cam.is_position_behind(aim):
		var a := cam.unproject_position(aim)
		_marks.draw_arc(a, 26, 0, TAU, 40, ink, 1.6, true)
		_marks.draw_arc(a, 3, 0, TAU, 12, ink, 1.6, true)
	if front.aimbot:
		var t: Node3D = front.aim_target()
		if t and not cam.is_position_behind(t.global_position):
			var s := cam.unproject_position(t.global_position)
			var red := Color(1.0, 0.2, 0.12, 0.95)
			_marks.draw_arc(s, 24, 0, TAU, 32, red, 2.5, true)
			for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				_marks.draw_line(s + d * 17, s + d * 34, red, 2.5)
	for t: Node3D in front.targets():
		_mark(cam, view, t.global_position, "%dm" % int(p.global_position.distance_to(t.global_position)), Color(0.95, 0.45, 0.3, 0.85))
	if front.coop and front.rival.visible and not front.rival.falling:
		_mark(cam, view, front.rival.global_position, front.net.rival_name, Color(0.55, 0.85, 1.0, 0.9))
	if front.going_home or p.hp < 45.0 or p.wounds > 0 or p.leak > 0.0 or p.ammo <= 0:
		_mark(cam, view, front.HOME + Vector3.UP * 12.0, "AERODROME", Color(0.75, 0.9, 0.7, 0.85))

func _mark(cam: Camera3D, view: Vector2, at: Vector3, text: String, c: Color) -> void:
	var font := ThemeDB.fallback_font
	var s := cam.unproject_position(at)
	var behind := cam.is_position_behind(at)
	if not behind and Rect2(Vector2.ZERO, view).grow(-30).has_point(s):
		_marks.draw_rect(Rect2(s - Vector2(13, 13), Vector2(26, 26)), c, false, 1.6)
		_marks.draw_string(font, s + Vector2(18, 6), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, c)
	else:
		var l := cam.to_local(at)
		var d := Vector2(l.x, -l.y).normalized()
		var e := view * 0.5 + d * minf(view.x, view.y) * 0.4
		var n := Vector2(-d.y, d.x)
		_marks.draw_colored_polygon(PackedVector2Array([e + d * 20, e + n * 10, e - n * 10]), c)
