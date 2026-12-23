extends Node3D
## Solara Bay, prototype slice: Ocean Strip, downtown grid, rooftop jump and the Stunt Yard.

const Kit = preload("res://scripts/kit.gd")
const Loop = preload("res://scripts/loop.gd")
const ROADS_X: Array[float] = [60.0, -20.0, -100.0, -180.0, -260.0, -340.0]
const Z_MIN := -400.0
const Z_MAX := 400.0
const PASTELS: Array[Color] = [Color("f7b7c8"), Color("9fe0d3"), Color("fbd9a5"), Color("b9c8f5"), Color("f6efe0"), Color("f59e8b"), Color("c9b3ee")]
const NEONS: Array[Color] = [Color("ff2fa0"), Color("25e2ff"), Color("ffb02e"), Color("a14bff"), Color("3dffa8")]
const HOTEL_NAMES: Array[String] = ["THE MIRAMAR", "CORAL CLUB", "FLAMINGO", "SOLARA", "LA PALMA", "THE TIDES INN", "AZUL", "SUNDOWN", "OCEANIA"]

var rng := RandomNumberGenerator.new()
var _facade := ShaderMaterial.new()
var _road := ShaderMaterial.new()
var _palms: Array[Transform3D] = []

func road_half(x: float) -> float:
	return 8.0 if x == 60.0 else 7.0

func _ready() -> void:
	rng.seed = 1986
	_facade.shader = preload("res://shaders/facade.gdshader")
	_road.shader = preload("res://shaders/road.gdshader")
	_environment()
	_ground()
	_roads()
	_blocks()
	_strip_details()
	_street_ramps()
	_rooftop_jump()
	_stunt_yard()
	_plant_palms()

func _environment() -> void:
	var sun_dir := Vector3(0.95, 0.13, -0.42).normalized()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/sky.gdshader")
	sm.set_shader_parameter("sun_dir", sun_dir)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.25
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.fog_enabled = true
	env.fog_light_color = Color("c0527f")
	env.fog_density = 0.0011
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.25
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.2
	env.adjustment_contrast = 1.06
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.look_at_from_position(Vector3(sun_dir.x, 0.42, sun_dir.z) * 100.0, Vector3.ZERO)
	sun.light_color = Color("ffa878")
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 260.0
	sun.shadow_blur = 1.4

func _ground() -> void:
	Kit.solid_box(self, Vector3(480, 2, 900), Vector3(-140, -1, 0), Kit.mat(Color("5b4a63"), 0.95))
	# the beach: flat, then sloping under the water
	Kit.solid_box(self, Vector3(50, 2, 900), Vector3(125, -1.0, 0), Kit.mat(Color("f0cfa0"), 0.95))
	var slope := Kit.prism(PackedVector2Array([Vector2(0, 0), Vector2(60, -7), Vector2(60, -9), Vector2(0, -9)]), 900)
	Kit.solid_mesh(self, slope, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(150, 0, 0)), Kit.mat(Color("e2b98c"), 0.9))
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(3000, 4000)
	water.mesh = pm
	var wm := ShaderMaterial.new()
	wm.shader = preload("res://shaders/water.gdshader")
	water.material_override = wm
	water.position = Vector3(1000, -0.75, 0)
	add_child(water)
	# invisible walls at the map edge
	for w: Array in [[Vector3(600, 80, 2), Vector3(-80, 40, -430)], [Vector3(600, 80, 2), Vector3(-80, 40, 430)], [Vector3(2, 80, 900), Vector3(-376, 40, 0)]]:
		Kit.solid_box(self, w[0], w[1], null)

func _strip_mesh(size: Vector2, pos: Vector3, axis: float, centre: float, half_w: float) -> void:
	var mi := MeshInstance3D.new()
	var p := PlaneMesh.new()
	p.size = size
	mi.mesh = p
	mi.material_override = _road
	mi.position = pos
	mi.set_instance_shader_parameter("axis", axis)
	mi.set_instance_shader_parameter("centre", centre)
	mi.set_instance_shader_parameter("half_w", half_w)
	add_child(mi)

func _roads() -> void:
	for x in ROADS_X:
		var h := road_half(x)
		_strip_mesh(Vector2(h * 2, 860), Vector3(x, 0.03, 0), 0.0, x, h)
	for i in range(-4, 5):
		_strip_mesh(Vector2(415, 14), Vector3(-140, 0.02, i * 100.0), 1.0, i * 100.0, 7.0)
	# sidewalks
	var walk := Kit.mat(Color("a58fa3"), 0.85)
	for i in range(-4, 4):
		var zc := i * 100.0 + 50.0
		for j in ROADS_X.size() - 1:
			var x1 := ROADS_X[j] - road_half(ROADS_X[j])
			var x0 := ROADS_X[j + 1] + road_half(ROADS_X[j + 1])
			Kit.box(self, Vector3(x1 - x0, 0.1, 86), Vector3((x0 + x1) * 0.5, 0.0, zc), walk)
	Kit.box(self, Vector3(9, 0.1, 860), Vector3(72.5, 0.0, 0), Kit.mat(Color("d9a3a8"), 0.8))
	Kit.box(self, Vector3(23, 0.06, 860), Vector3(88.5, 0.0, 0), Kit.mat(Color("37704f"), 0.95))

func building(size: Vector3, base: Vector3, tint: Color, glassy := 0.0) -> void:
	var body := Kit.solid_box(self, size, base + Vector3.UP * size.y * 0.5, null)
	var mi := MeshInstance3D.new()
	mi.mesh = _unit_box()
	mi.scale = size
	mi.material_override = _facade
	mi.set_instance_shader_parameter("dims", size)
	mi.set_instance_shader_parameter("tint", tint)
	mi.set_instance_shader_parameter("seed", rng.randf() * 50.0)
	mi.set_instance_shader_parameter("glassy", glassy)
	body.add_child(mi)

var _ub: BoxMesh
func _unit_box() -> BoxMesh:
	if _ub == null:
		_ub = BoxMesh.new()
	return _ub

func _is_reserved(col: int, zi: int) -> bool:
	# garage, stunt yard blocks and the rooftop-jump blocks
	return (col == 0 and zi == 1) or (col in [1, 2] and zi in [1, 2]) or (col == 1 and zi in [0, -1, -2])

func _blocks() -> void:
	for zi in range(-4, 4):
		var zc := zi * 100.0 + 50.0
		for col in ROADS_X.size() - 1:
			if _is_reserved(col, zi):
				continue
			var x1 := ROADS_X[col] - road_half(ROADS_X[col])
			var x0 := ROADS_X[col + 1] + road_half(ROADS_X[col + 1])
			var xc := (x0 + x1) * 0.5
			if col == 0:
				for k in 3:
					_hotel(Vector3(x1 - 15.0, 0, zc - 29.0 + k * 29.0))
				for k in 2:
					building(Vector3(18, rng.randf_range(9, 20), 34), Vector3(x0 + 15.0, 0, zc - 20.0 + k * 40.0), PASTELS[rng.randi() % PASTELS.size()])
			else:
				var d := Vector2(xc + 220.0, zc + 150.0).length()
				var tall := clampf(1.0 - d / 330.0, 0.0, 1.0)
				for a: float in [-1.0, 1.0]:
					for b: float in [-1.0, 1.0]:
						var h := lerpf(10.0, 135.0, tall * tall) * rng.randf_range(0.6, 1.25)
						_tower(Vector3(xc + a * 15.5, 0, zc + b * 20.0), h)

func _tower(base: Vector3, h: float) -> void:
	var w := rng.randf_range(18, 24)
	var dep := rng.randf_range(24, 31)
	if h < 28.0:
		building(Vector3(w, h, dep), base, PASTELS[rng.randi() % PASTELS.size()])
		return
	var tints: Array[Color] = [Color("2c3358"), Color("3d2c58"), Color("23465a"), Color("5a3350")]
	var tint := tints[rng.randi() % 4]
	building(Vector3(w, h * 0.72, dep), base, tint, 1.0)
	building(Vector3(w * 0.74, h * 0.28, dep * 0.74), base + Vector3.UP * h * 0.72, tint, 1.0)
	var neon := Kit.neon(NEONS[rng.randi() % NEONS.size()], 2.6)
	Kit.box(self, Vector3(w + 0.3, 0.5, dep + 0.3), base + Vector3.UP * h * 0.72, neon)
	Kit.box(self, Vector3(w * 0.74 + 0.3, 0.6, dep * 0.74 + 0.3), base + Vector3.UP * h, neon)
	if rng.randf() < 0.5:
		Kit.cyl(self, 0.1, 0.4, 16, base + Vector3.UP * (h + 8.0), Kit.mat(Color("9a9ab0"), 0.4, 0.7), 6)
		Kit.box(self, Vector3.ONE * 0.8, base + Vector3.UP * (h + 16.0), Kit.neon(Color("ff2040"), 6.0))

## Art-deco hotel facing the sea (+X).
func _hotel(base: Vector3) -> void:
	var c := PASTELS[rng.randi() % PASTELS.size()]
	var accent := PASTELS[rng.randi() % PASTELS.size()].lightened(0.35)
	var n := NEONS[rng.randi() % NEONS.size()]
	var h := rng.randi_range(4, 8) * 3.4 + 1.4
	var trim := Kit.mat(accent, 0.6)
	building(Vector3(18, h, 25), base, c)
	building(Vector3(16, 3.0, 13), base + Vector3.UP * h, c)
	building(Vector3(14, 2.4, 7), base + Vector3.UP * (h + 3.0), c)
	var front := base.x + 9.0
	Kit.box(self, Vector3(1.4, h + 8.5, 2.4), Vector3(front + 0.4, (h + 8.5) * 0.5, base.z), trim)
	for s: float in [-1.0, 1.0]:
		Kit.box(self, Vector3(0.18, h + 7.0, 0.18), Vector3(front + 1.2, (h + 9.0) * 0.5, base.z + s * 1.25), Kit.neon(n, 3.5))
	var y := 4.6
	while y < h - 1.0:
		for s: float in [-1.0, 1.0]:
			Kit.box(self, Vector3(1.0, 0.22, 10.6), Vector3(front + 0.4, y, base.z + s * 7.0), trim)
		y += 3.4
	Kit.box(self, Vector3(3.6, 0.35, 23), Vector3(front + 1.6, 3.7, base.z), trim)
	Kit.box(self, Vector3(3.7, 0.14, 23.1), Vector3(front + 1.6, 3.5, base.z), Kit.neon(n, 3.0))
	var label := Label3D.new()
	label.text = HOTEL_NAMES[rng.randi() % HOTEL_NAMES.size()]
	label.font_size = 160
	label.pixel_size = 0.011
	label.outline_size = 48
	label.double_sided = false
	label.outline_modulate = Color("1a0b2e")
	label.modulate = n.lightened(0.55)
	label.position = Vector3(front + 3.5, 4.9, base.z)
	label.rotation.y = PI / 2
	add_child(label)

func _strip_details() -> void:
	for i in range(-28, 29):
		var z := i * 15.0 + 5.0
		if absf(fposmod(z + 50.0, 100.0) - 50.0) < 9.0:
			continue
		_palms.append(_palm_xf(Vector3(80.0, 0, z)))
		if i % 2 == 0:
			_palms.append(_palm_xf(Vector3(94.0 + rng.randf() * 5.0, 0, z + rng.randf_range(-4, 4))))
			if z < 105.0 or z > 195.0:
				_palms.append(_palm_xf(Vector3(48.5, 0, z)))
	for i in range(-8, 9):
		_lamp(Vector3(76.5, 0, i * 50.0 + 25.0))
	var cols: Array[Color] = [Color("ff5f8f"), Color("3ad0c5"), Color("ffc04d")]
	for i in range(-4, 5):
		_lifeguard_tower(Vector3(132, 0, i * 95.0 + 30.0), cols[posmod(i, 3)])
	for i in 80:
		var p := Vector3(rng.randf_range(106, 145), 0, rng.randf_range(-390, 390))
		var c := cols[rng.randi() % 3]
		if p.distance_to(Vector3(112, 0, 170)) < 20.0:
			continue
		var pole := Kit.cyl(self, 0.04, 0.04, 2.3, p + Vector3.UP * 1.15, Kit.mat(Color.WHITE, 0.6), 6)
		pole.rotation.z = 0.1
		Kit.cyl(self, 0.05, 1.6, 0.6, p + Vector3(-0.1, 2.3, 0), Kit.mat(c, 0.8), 8)
		Kit.box(self, Vector3(0.9, 0.05, 2.0), p + Vector3(1.4, 0.05, 0), Kit.mat(cols[rng.randi() % 3].lightened(0.3), 0.9))

func _palm_xf(p: Vector3) -> Transform3D:
	var s := rng.randf_range(0.85, 1.25)
	return Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), p)

func _lamp(p: Vector3) -> void:
	Kit.cyl(self, 0.07, 0.12, 7.0, p + Vector3.UP * 3.5, Kit.mat(Color("e9dfe8"), 0.5, 0.3), 8)
	Kit.box(self, Vector3(2.6, 0.12, 0.3), p + Vector3(-1.2, 7.0, 0), Kit.neon(Color("ff6ab8"), 3.0))
	var l := OmniLight3D.new()
	l.position = p + Vector3(-2.5, 6.4, 0)
	l.light_color = Color("ff7ec0")
	l.light_energy = 3.0
	l.omni_range = 17.0
	l.distance_fade_enabled = true
	l.distance_fade_begin = 130.0
	l.distance_fade_length = 40.0
	add_child(l)

func _lifeguard_tower(p: Vector3, c: Color) -> void:
	Kit.solid_box(self, Vector3(4, 0.3, 4), p + Vector3.UP * 2.6, Kit.mat(Color.WHITE, 0.7))
	Kit.solid_box(self, Vector3(3, 2.3, 3), p + Vector3.UP * 3.9, Kit.mat(c, 0.7))
	Kit.box(self, Vector3(4.6, 0.25, 4.6), p + Vector3.UP * 5.2, Kit.mat(Color("fff0d0"), 0.7))
	for a: float in [-1.5, 1.5]:
		for b: float in [-1.5, 1.5]:
			Kit.box(self, Vector3(0.25, 2.6, 0.25), p + Vector3(a, 1.3, b), Kit.mat(Color.WHITE, 0.7))
	# launch ramp up the south side
	kicker(p + Vector3(0, 0, 10.0), 0.0, 8.0, 2.7, 4.0, c)

## Curved kicker. `pos` is the foot, `yaw` 0 launches toward -Z.
func kicker(pos: Vector3, yaw: float, length: float, height: float, width: float, c: Color) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		var t := i / 12.0
		pts.append(Vector2(-length * t, height * pow(t, 1.65)))
	pts.append(Vector2(-length, 0))
	var xf := Transform3D(Basis(Vector3.UP, yaw), pos + Vector3.UP * 0.03)
	var body := Kit.solid_mesh(self, Kit.prism(pts, width), xf, Kit.mat(Color("33245c"), 0.45, 0.2))
	for i in range(1, 12, 2):
		var t := (i + 0.5) / 12.0
		var a := Vector3(0, height * pow(t, 1.65) + 0.05, -length * t)
		var slope := atan(height * 1.65 * pow(t, 0.65) / length)
		var s := Kit.box(body, Vector3(width * 0.55, 0.03, length * 0.03 + 0.08), a, Kit.neon(c, 2.4))
		s.rotation.x = slope
	Kit.box(body, Vector3(width, 0.16, 0.16), Vector3(0, height, -length), Kit.neon(c, 4.0))

## Straight slope between two heights, along local -Z.
func slope(pos: Vector3, yaw: float, length: float, h0: float, h1: float, width: float, material: Material) -> void:
	var pts := PackedVector2Array([Vector2(0, -0.3), Vector2(0, h0), Vector2(-length, h1), Vector2(-length, -0.3)])
	Kit.solid_mesh(self, Kit.prism(pts, width), Transform3D(Basis(Vector3.UP, yaw), pos), material)

func add_loop(pos: Vector3, yaw := 0.0) -> void:
	var l := Loop.new()
	l.position = pos
	l.rotation.y = yaw
	add_child(l)

func _street_ramps() -> void:
	kicker(Vector3(60, 0, 95), 0.0, 9, 2.3, 7, NEONS[0])
	add_loop(Vector3(60, 0.02, -45))
	kicker(Vector3(60, 0, -235), 0.0, 12, 3.6, 8, NEONS[1])
	kicker(Vector3(60, 0, 330), 0.0, 8, 1.8, 6, NEONS[2])
	kicker(Vector3(-180, 0, -30), 0.0, 11, 3.0, 7, NEONS[3])
	kicker(Vector3(-100, 0, -240), PI, 10, 2.8, 7, NEONS[4])
	kicker(Vector3(-140, 0, 0), PI / 2, 9, 2.4, 7, NEONS[1])
	kicker(Vector3(-220, 0, -200), PI / 2, 10, 2.8, 7, NEONS[0])
	kicker(Vector3(118, 0, 0), 0.0, 9, 2.6, 7, NEONS[2])
	kicker(Vector3(115, 0, -200), PI, 9, 2.6, 7, NEONS[3])

func _rooftop_jump() -> void:
	var con := Kit.mat(Color("8b7d92"), 0.85)
	var deck := Kit.mat(Color("3a3348"), 0.6)
	# parking garage: ramp up, roof, kicker over the cross street, landing roof, ramp down
	slope(Vector3(-60, 0, -8), 0.0, 44, 0.0, 9.0, 12, deck)
	Kit.solid_box(self, Vector3(46, 0.8, 41), Vector3(-60, 8.6, -72.5), deck)
	for lvl: float in [0.0, 3.0, 6.0]:
		Kit.box(self, Vector3(45, 1.0, 40), Vector3(-60, lvl + 0.5, -72.5), con)
		Kit.box(self, Vector3(42, 0.12, 38), Vector3(-60, lvl + 2.9, -72.5), Kit.neon(NEONS[1], 1.4))
	Kit.solid_box(self, Vector3(38, 8.2, 38), Vector3(-60, 4.1, -72.5), Kit.mat(Color("1a1626"), 0.9))
	for a: float in [-22.0, 22.0]:
		Kit.solid_box(self, Vector3(0.6, 1.0, 41), Vector3(-60 + a, 9.5, -72.5), con)
		Kit.box(self, Vector3(0.7, 0.12, 41), Vector3(-60 + a, 10.05, -72.5), Kit.neon(NEONS[0], 3.0))
	kicker(Vector3(-60, 9.0, -83), 0.0, 10, 2.2, 12, NEONS[0])
	building(Vector3(46, 6.5, 46), Vector3(-60, 0, -136), Color("f59e8b"))
	Kit.box(self, Vector3(46.4, 0.3, 46.4), Vector3(-60, 6.4, -136), Kit.neon(NEONS[2], 2.4))
	Kit.box(self, Vector3(45.8, 0.1, 45.8), Vector3(-60, 6.52, -136), deck)
	slope(Vector3(-60, 0, -158.5), 0.0, 33, 6.5, 0.0, 14, deck)

func _stunt_yard() -> void:
	var pad := Kit.mat(Color("2b2440"), 0.5)
	Kit.box(self, Vector3(146, 0.08, 186), Vector3(-100, 0.03, 200), pad)
	for i in 8:
		Kit.box(self, Vector3(146, 0.02, 0.15), Vector3(-100, 0.08, 118 + i * 24.0), Kit.neon(NEONS[3], 1.3))
	# mega ramp with a long landing
	slope(Vector3(-50, 0, 288), 0.0, 34, 0.0, 7.5, 12, Kit.mat(Color("33245c"), 0.45, 0.2))
	kicker(Vector3(-50, 7.45, 254), 0.0, 12, 2.5, 12, NEONS[0])
	Kit.solid_box(self, Vector3(12, 7.4, 12), Vector3(-50, 3.7, 248), Kit.mat(Color("33245c"), 0.45, 0.2))
	slope(Vector3(-50, 0, 192), 0.0, 40, 7.0, 0.0, 16, Kit.mat(Color("4a2a66"), 0.5, 0.2))
	# twin loops
	add_loop(Vector3(-100, 0.06, 225))
	add_loop(Vector3(-100, 0.06, 165))
	# kicker lane
	for i in 3:
		kicker(Vector3(-140, 0.03, 275 - i * 52.0), 0.0, 9, 1.8 + i * 0.8, 9, NEONS[i])
	# container stacks
	var cols: Array[Color] = [Color("e0457b"), Color("2ab7b0"), Color("f2a541"), Color("6b4fd1"), Color("e8e3ee")]
	for i in 9:
		var levels := rng.randi_range(1, 3)
		for l in levels:
			_container(Vector3(-166, 1.35 + l * 2.7, 120 + i * 20.0), cols[rng.randi() % 5])
	for i in 5:
		_container(Vector3(-32, 1.35, 122 + i * 34.0), cols[rng.randi() % 5])
	var sign_label := Label3D.new()
	sign_label.text = "STUNT YARD"
	sign_label.font_size = 256
	sign_label.pixel_size = 0.03
	sign_label.modulate = Color(3.2, 0.7, 2.2)
	sign_label.outline_size = 0
	sign_label.position = Vector3(-100, 32, 296)
	sign_label.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(sign_label)

func _container(p: Vector3, c: Color) -> void:
	var b := Kit.solid_box(self, Vector3(2.6, 2.6, 12), p, Kit.mat(c, 0.6, 0.2))
	for i in 11:
		Kit.box(b, Vector3(2.68, 2.3, 0.14), Vector3(0, 0, -5.0 + i), Kit.mat(c.darkened(0.25), 0.7, 0.2))

func _plant_palms() -> void:
	for x: float in [-20.0, -100.0, -180.0]:
		for i in range(-4, 4):
			for k: float in [22.0, 50.0, 78.0]:
				for s: float in [-1.0, 1.0]:
					var z := i * 100.0 + k
					if z > 95.0 and z < 305.0:
						continue
					_palms.append(_palm_xf(Vector3(x + s * 8.2, 0, z)))
	# trunk
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var curve := func(t: float) -> Vector3: return Vector3(1.3 * t * t, 9.0 * t, 0)
	for i in 8:
		var a: Vector3 = curve.call(i / 8.0)
		var b: Vector3 = curve.call((i + 1) / 8.0)
		for k in 7:
			var u := TAU * k / 7.0
			var v := TAU * (k + 1) / 7.0
			var du := Vector3(cos(u), 0, sin(u))
			var dv := Vector3(cos(v), 0, sin(v))
			var ra := lerpf(0.25, 0.14, i / 8.0) * 1.12
			var rb := lerpf(0.25, 0.14, (i + 1) / 8.0)
			Kit.quad(st, a + du * ra, a + dv * ra, b + dv * rb, b + du * rb, du + dv)
	_multi(st.commit(), Kit.mat(Color("8a6a58"), 0.9))
	# fronds
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top: Vector3 = curve.call(1.0)
	for f in 13:
		var ang := TAU * f / 13.0
		var dir := Vector3(cos(ang), 0, sin(ang))
		var side := Vector3(-dir.z, 0, dir.x)
		var lift := 1.3 if f % 2 == 0 else 0.5
		var prev := top
		var pw := 0.12
		for s in range(1, 7):
			var t := s / 6.0
			var p := top + dir * 3.7 * t + Vector3.UP * (lift * sin(t * 2.2) - 2.1 * t * t)
			var w := 0.62 * sin(PI * minf(t * 0.93 + 0.05, 1.0)) + 0.02
			var droop := Vector3.DOWN * w * 0.5
			for sg: float in [-1.0, 1.0]:
				Kit.quad(st, prev, prev + side * sg * pw - Vector3.UP * pw * 0.5, p + side * sg * w + droop, p, Vector3.UP + side * sg * 0.4)
			prev = p
			pw = w
	var leaf := Kit.mat(Color("2f9068"), 0.6).duplicate() as StandardMaterial3D
	leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	_multi(st.commit(), leaf)
	var body := StaticBody3D.new()
	for xf in _palms:
		var cs := CollisionShape3D.new()
		var c := CylinderShape3D.new()
		c.radius = 0.25
		c.height = 5.0
		cs.shape = c
		cs.position = xf.origin + Vector3.UP * 2.5
		body.add_child(cs)
	add_child(body)

func _multi(mesh: Mesh, material: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = _palms.size()
	for i in _palms.size():
		mm.set_instance_transform(i, _palms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = material
	add_child(mi)
