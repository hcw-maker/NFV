extends Node3D
## HYPERPARK: floating car park with a turntable. Stop on the pad to open the shop.

signal opened
signal closed
signal purchased(key: String)

const Kit = preload("res://scripts/kit.gd")
const Up = preload("res://scripts/upgrades.gd")
const Shop = preload("res://scripts/shop.gd")
const PAD := 5.0
const HOVER := 1.35

var car: RigidBody3D
var score: Node
var cam: Camera3D
var hud: CanvasLayer
var is_open := false
var borrowed := false     # sitting in the other player's car
var _armed := true
var _angle := 0.0
var _shop: CanvasLayer
var _rings: Array[Node3D] = []
var _lifts: Array[Node3D] = []
var _t := 0.0

func _ready() -> void:
	_build()

func _physics_process(dt: float) -> void:
	var flat := car.global_position - global_position
	var near := Vector2(flat.x, flat.z).length() < PAD and flat.y < 3.0
	if is_open:
		_angle += dt * 0.45
		var rise := move_toward(car.global_position.y, HOVER + sin(_t * 1.6) * 0.06, dt * 1.6)
		car.global_transform = Transform3D(Basis(Vector3.UP, _angle), Vector3(global_position.x, rise, global_position.z))
		_orbit(dt)
	elif near and _armed and car.driven and car.linear_velocity.length() < 3.0 and car.grounded > 0:
		open()
	elif Vector2(flat.x, flat.z).length() > PAD + 2.5:
		_armed = true

func _process(dt: float) -> void:
	_t += dt
	for i in _rings.size():
		_rings[i].rotation.y += dt * (0.5 if i % 2 == 0 else -0.35)
	for i in _lifts.size():
		_lifts[i].position.y = 12.5 + sin(_t * 0.5 + i * PI) * 11.0

func open() -> void:
	if is_open:
		return
	is_open = true
	_armed = false
	if score.combo > 0:
		score.bank()
	score.set_physics_process(false)
	car.dock(true)
	_angle = car.global_rotation.y
	cam.set_process(false)
	cam.h_offset = 0.0
	hud.visible = false
	_shop = Shop.new()
	_shop.garage = self
	add_child(_shop)
	opened.emit()

func close() -> void:
	if not is_open:
		return
	is_open = false
	_shop.queue_free()
	car.dock(false)
	car.teleport(Transform3D(Basis(Vector3.UP, -PI / 2), global_position + Vector3.UP * 0.75))
	car.respawned.emit()
	score.set_physics_process(true)
	cam.v_offset = 0.0
	cam.h_offset = 0.0
	cam.set_process(true)
	hud.visible = true
	closed.emit()

func buy(k: String) -> bool:
	if borrowed:
		return false
	var price: int = Up.cost(car.levels[k])
	if price < 0 or (score.coins < price and not score.infinite):
		return false
	if not score.infinite:
		score.coins -= price
	car.levels[k] += 1
	car.apply_levels()
	purchased.emit(k)
	return true

func _orbit(dt: float) -> void:
	var view := get_viewport().get_visible_rect().size
	var tall := view.x <= view.y * 1.25
	var a := 0.75 + sin(_t * 0.2) * 0.35
	var focus := global_position + Vector3(0, 1.5, 0)
	var dist := 9.5 if tall else 7.8
	var goal := focus + Vector3(cos(a) * dist, 1.7, sin(a) * dist)
	var k := 1.0 - exp(-dt * 3.0)
	cam.global_position = cam.global_position.lerp(goal, k)
	cam.look_at(focus)
	cam.fov = lerpf(cam.fov, 55.0, k)
	# slide the car into the free space beside (or above) the shop panel
	cam.h_offset = lerpf(cam.h_offset, 0.0 if tall else 1.9, k)
	cam.v_offset = lerpf(cam.v_offset, -2.2 if tall else 0.0, k)

func _build() -> void:
	var dark := Kit.mat(Color("1d1836"), 0.18, 0.5)
	var hull := Kit.mat(Color("cfd3ea"), 0.3, 0.5)
	var pink := Kit.neon(Color("ff2fa0"), 3.0)
	var cyan := Kit.neon(Color("25e2ff"), 3.0)
	Kit.box(self, Vector3(62, 0.05, 80), Vector3(1.5, 0.06, 0), dark)
	# runway arrows from the street to the pad
	for i in 6:
		for s: float in [-1.0, 1.0]:
			var arrow := Kit.box(self, Vector3(2.2, 0.03, 0.3), Vector3(10.0 + i * 4.2, 0.1, s * 0.7), cyan)
			arrow.rotation.y = s * -0.72
	for s: float in [-1.0, 1.0]:
		Kit.box(self, Vector3(24, 0.05, 0.18), Vector3(20, 0.1, s * 6.0), pink)
	# turntable
	_ring(self, 5.0, 0.14, 0.12, cyan)
	_ring(self, 3.3, 0.08, 0.12, pink)
	for r: float in [4.2, 5.8]:
		var spinner := Node3D.new()
		add_child(spinner)
		_rings.append(spinner)
		for i in 8:
			var seg := Kit.box(spinner, Vector3(0.12, 0.05, 1.1), Vector3(cos(TAU * i / 8.0) * r, 0.13, sin(TAU * i / 8.0) * r), pink if r > 5.0 else cyan)
			seg.rotation.y = -TAU * i / 8.0
	# floating decks, no supports: thrusters do the work
	var decks: Array[Vector2] = [Vector2(24, 10), Vector2(20, 17), Vector2(16, 24)]
	for d in decks.size():
		var r := decks[d].x
		var y := decks[d].y
		var body := StaticBody3D.new()
		body.position.y = y
		add_child(body)
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = r
		shape.height = 0.9
		cs.shape = shape
		body.add_child(cs)
		Kit.cyl(body, r, r - 1.6, 0.9, Vector3.ZERO, hull, 48)
		Kit.cyl(body, r + 0.12, r + 0.12, 0.16, Vector3(0, 0.3, 0), pink if d % 2 == 0 else cyan, 48)
		_ring(body, r - 4.0, 0.12, -0.5, cyan if d % 2 == 0 else pink)
		_ring(body, r * 0.45, 0.12, -0.5, cyan)
		for i in 10 - d * 2:
			var a := TAU * i / (10 - d * 2)
			_parked(body, Vector3(cos(a) * (r - 3.6), 0.95, sin(a) * (r - 3.6)), -a - PI / 2, i + d * 3)
		for i in 4:
			var a := TAU * (i + 0.5) / 4.0
			var p := Vector3(cos(a) * (r - 2.5), 0, sin(a) * (r - 2.5))
			Kit.cyl(body, 1.0, 0.7, 0.8, p + Vector3.DOWN * 0.8, dark, 16)
			Kit.cyl(body, 0.6, 0.1, 1.8, p + Vector3.DOWN * 2.0, _beam(Color("25e2ff"), 0.35), 16)
	for s: float in [-1.0, 1.0]:
		var lift := Node3D.new()
		lift.position = Vector3(-6, 12, s * 28.5)
		add_child(lift)
		Kit.cyl(lift, 3.2, 2.6, 0.4, Vector3.ZERO, hull, 24)
		_ring(lift, 3.2, 0.1, 0.1, pink)
		_parked(lift, Vector3(0, 0.75, 0), 0.0, 2 if s > 0 else 5)
		_lifts.append(lift)
	# landmark beam and sign
	Kit.cyl(self, 1.4, 1.4, 160, Vector3(0, 105, 0), _beam(Color("ff2fa0"), 0.16), 24)
	for yaw: float in [PI / 2, 0.0, PI]:
		var l := Label3D.new()
		l.text = "HYPERPARK"
		l.font_size = 220
		l.pixel_size = 0.02
		l.modulate = Color("c8f8ff")
		l.outline_modulate = Color("ff2fa0")
		l.outline_size = 40
		l.double_sided = false
		l.position = Vector3(sin(yaw), 0, cos(yaw)) * 24.8 + Vector3.UP * 13.3
		l.rotation.y = yaw
		add_child(l)
	for p: Array in [[Vector3(6, 7, 6), Color("7ae8ff")], [Vector3(-6, 7, -6), Color("ff6ac0")], [Vector3(7, 4, -5), Color("fff0dd")]]:
		var o := OmniLight3D.new()
		o.position = p[0]
		o.light_color = p[1]
		o.light_energy = 4.0
		o.omni_range = 18.0
		add_child(o)

func _beam(c: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(c, alpha)
	return m

func _ring(parent: Node3D, r: float, thick: float, y: float, material: Material) -> void:
	var mi := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = r - thick
	t.outer_radius = r + thick
	t.rings = 48
	t.ring_segments = 6
	mi.mesh = t
	mi.material_override = material
	mi.position.y = y
	parent.add_child(mi)

func _parked(parent: Node3D, pos: Vector3, yaw: float, i: int) -> void:
	var cols: Array[Color] = [Color("ff4d8d"), Color("2ad1c9"), Color("ffb13d"), Color("7b5bff"), Color("f3f1fa"), Color("30333f")]
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	parent.add_child(n)
	for part: Array in [
		[PackedVector2Array([Vector2(-2.2, -0.1), Vector2(-2.3, 0.1), Vector2(-0.6, 0.5), Vector2(2.1, 0.55), Vector2(2.2, -0.05)]), 1.8, Kit.mat(cols[i % 6], 0.25, 0.5)],
		[PackedVector2Array([Vector2(-1.0, 0.4), Vector2(0.1, 0.9), Vector2(1.0, 0.88), Vector2(1.9, 0.5)]), 1.4, Kit.mat(Color("0d1420"), 0.08, 0.6)]]:
		var mi := MeshInstance3D.new()
		mi.mesh = Kit.prism(part[0], part[1], 0.8)
		mi.material_override = part[2]
		n.add_child(mi)
	Kit.box(n, Vector3(1.5, 0.05, 3.4), Vector3(0, -0.2, 0), Kit.neon(Color("25e2ff"), 2.0))
