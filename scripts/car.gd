extends RigidBody3D
## Arcade raycast-suspension car. Forward is -Z.
## Tuning lives in `stats`, which is always derived from the upgrade `levels`.

const Kit = preload("res://scripts/kit.gd")
const Up = preload("res://scripts/upgrades.gd")

signal crashed(force: float)
signal respawned

# The Rustbucket: proudly mid.
var levels := Up.fresh()
var stats := Up.stats(levels)
var docked := false
var puppet := false        # the other player's car, driven by net.gd
var free_play := false     # free play: boost never runs out
var driven := true         # false while the driver is out on foot
var _hop_cool := 0.0
var _mods: Node3D
var _shabby: Array[Node3D] = []

const RADIUS := 0.36
const TRAVEL := 0.35
const RAY_UP := 0.5
const GRAVITY := 16.5
const MOUNTS: Array[Vector3] = [
	Vector3(-0.86, 0, -1.32), Vector3(0.86, 0, -1.32),
	Vector3(-0.86, 0, 1.28), Vector3(0.86, 0, 1.28)]

var throttle := 0.0
var steer := 0.0
var handbrake := false
var boosting := false
var boost := 0.5
var grounded := 0
var ground_normal := Vector3.UP
var slip := 0.0
var in_loop: Node3D = null
var bot := {}            # autotest input override
var _prev_vel := Vector3.ZERO
var _flip_time := 0.0
var _safe := Transform3D.IDENTITY
var _safe_timer := 0.0
var _wheels: Array[Node3D] = []
var _spin := 0.0
var _flames: Array[GPUParticles3D] = []
var _smoke: Array[GPUParticles3D] = []
var _brake_mat: StandardMaterial3D
var _grace := 0.5
const PAINTS: Array[Color] = [Color("3f9c97"), Color("d8483f")]
var paint_id := 0
var _paint: StandardMaterial3D

func _ready() -> void:
	mass = 1200.0
	gravity_scale = 0.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.1, 0)
	inertia = Vector3(2300, 2500, 900)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.4
	can_sleep = false
	continuous_cd = true
	collision_layer = 2
	collision_mask = 1  # ragdolls must never shove the car; crowd.gd punts them instead
	var pm := PhysicsMaterial.new()
	pm.friction = 0.15
	pm.bounce = 0.05
	physics_material_override = pm
	var cs := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for s: float in [-1.0, 1.0]:
		for p: Vector2 in [Vector2(-1.9, -0.12), Vector2(-2.1, 0.12), Vector2(-2.05, 0.4), Vector2(-0.5, 0.98), Vector2(1.0, 0.98), Vector2(2.05, 0.5), Vector2(2.1, 0.12), Vector2(1.9, -0.12)]:
			pts.append(Vector3(s * (0.9 if p.y < 0.6 else 0.65), p.y, p.x))
	hull.points = pts
	cs.shape = hull
	add_child(cs)
	if puppet:
		collision_layer = 0
		collision_mask = 0
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	_build_visual()
	apply_levels()
	_safe = global_transform

func forward_speed() -> float:
	return linear_velocity.dot(-global_basis.z)

func teleport(xf: Transform3D, vel := Vector3.ZERO) -> void:
	global_transform = xf
	linear_velocity = vel
	angular_velocity = Vector3.ZERO
	_prev_vel = vel
	_grace = 0.4
	reset_physics_interpolation()

func recover() -> void:
	var f := -global_basis.z
	f.y = 0.0
	if f.length() < 0.1:
		f = Vector3.FORWARD
	teleport(Transform3D(Basis.looking_at(f.normalized()), global_position + Vector3.UP * 1.2))
	respawned.emit()

func to_safety() -> void:
	teleport(_safe)
	respawned.emit()

func _read_input(dt: float) -> void:
	var target := Input.get_axis("steer_right", "steer_left")
	throttle = Input.get_axis("brake", "accelerate")
	handbrake = Input.is_action_pressed("handbrake")
	var want_boost := Input.is_action_pressed("boost")
	if not driven:
		target = 0.0
		throttle = 0.0
		handbrake = true
		want_boost = false
	if not bot.is_empty():
		target = bot.get("steer", 0.0)
		throttle = bot.get("throttle", 0.0)
		want_boost = bot.get("boost", false)
		handbrake = bot.get("handbrake", false)
	steer = move_toward(steer, target, dt * (5.0 if absf(target) > 0.01 else 7.0))
	if free_play:
		boost = 1.0
	boosting = want_boost and boost > 0.0
	if boosting:
		boost = maxf(0.0, boost - dt * stats.boost_drain)
	else:
		boost = minf(1.0, boost + dt * 0.03)

## A bump from the other player; not a wreck.
func shove(dv: Vector3, spin := Vector3.ZERO) -> void:
	linear_velocity += dv
	angular_velocity += spin
	_prev_vel = linear_velocity
	_grace = maxf(_grace, 0.15)

func puppet_step(xf: Transform3D, vel: Vector3, wheel: float, flags: int, dt: float) -> void:
	if global_position.distance_to(xf.origin) > 12.0:
		global_transform = xf
		reset_physics_interpolation()
	else:
		global_transform = global_transform.interpolate_with(xf, minf(1.0, dt * 16.0)).orthonormalized()
	_spin = fmod(_spin + vel.dot(global_basis.z) / RADIUS * dt, TAU)
	for i in 4:
		_wheels[i].position = MOUNTS[i] - Vector3(0, 0.2, 0)
		_wheels[i].rotation = Vector3(_spin, wheel * 0.35 if i < 2 else 0.0, 0)
	for f in _flames:
		f.emitting = flags & 1 != 0
	for s in _smoke:
		s.emitting = flags & 2 != 0

## Hands the car over to the garage (kinematic) and back.
func dock(on: bool) -> void:
	docked = on
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = on
	boosting = false
	throttle = 0.0
	steer = 0.0
	slip = 0.0
	_effects()

func _hop(dt: float) -> void:
	_hop_cool -= dt
	var want: bool = Input.is_action_just_pressed("hop") or bot.get("hop", false)
	if want and stats.hop > 0.0 and grounded >= 2 and _hop_cool <= 0.0 and not in_loop:
		_hop_cool = 1.2
		apply_central_impulse(Vector3.UP * mass * stats.hop)

func _physics_process(dt: float) -> void:
	if docked or puppet:
		return
	_read_input(dt)
	if driven:
		_hop(dt)
	if driven and Input.is_action_just_pressed("reset_car"):
		recover()
	if global_position.y < -1.6:
		crashed.emit(99.0)
		to_safety()
		return
	_detect_crash(dt)

	var up := global_basis.y
	var speed := forward_speed()
	var abs_speed := absf(speed)
	var max_angle := lerpf(0.58, 0.11, clampf(abs_speed / 42.0, 0.0, 1.0))
	var steer_angle := steer * max_angle
	var space := get_world_3d().direct_space_state
	var com := global_transform * center_of_mass
	var normal_sum := Vector3.ZERO
	var hits: Array[Dictionary] = []
	grounded = 0
	for i in 4:
		var mount := global_transform * MOUNTS[i]
		var from := mount + up * RAY_UP
		var q := PhysicsRayQueryParameters3D.create(from, mount - up * (TRAVEL + RADIUS), 1)
		var hit := space.intersect_ray(q)
		var drop := TRAVEL
		if hit:
			var d := from.distance_to(hit.position) - RAY_UP
			drop = clampf(d - RADIUS, -0.05, TRAVEL)
			var n: Vector3 = hit.normal
			if n.dot(up) < 0.0:
				n = -n
			if n.dot(up) > 0.4:
				hit.comp = TRAVEL + RADIUS - d
				hit.n = n
				hit.i = i
				hits.append(hit)
				normal_sum += n
				grounded += 1
		_animate_wheel(i, drop, steer_angle)
	if grounded > 0:
		ground_normal = normal_sum.normalized()

	in_loop = _find_loop() if grounded >= 1 or in_loop else null
	if in_loop:
		# Loop magnetism: gravity turns into the track so a decent run-up always sticks.
		apply_central_force(-up * mass * 15.0 + Vector3.DOWN * mass * 4.5)
		_loop_assist(dt)
	else:
		apply_central_force(Vector3.DOWN * mass * GRAVITY)

	for h in hits:
		var rel: Vector3 = h.position - com
		var vel := linear_velocity + angular_velocity.cross(rel)
		var comp: float = h.comp
		var spring := comp * 33000.0 + maxf(0.0, comp - 0.25) * 190000.0
		var load := clampf(spring - vel.dot(h.n) * 3900.0, 0.0, 90000.0)
		apply_force(h.n * load, h.position - global_position)
		var fwd := -global_basis.z
		if h.i < 2:
			fwd = fwd.rotated(up, steer_angle)
		fwd = fwd.slide(h.n).normalized()
		var side := fwd.cross(h.n).normalized()
		var lat := vel.dot(side)
		var mu: float = stats.grip
		if handbrake:
			mu *= 0.95 if h.i < 2 else 0.38
		var max_f := mu * maxf(load, mass * 2.4)
		var lat_f := clampf(-lat * mass * 0.25 * 0.22 / dt, -max_f, max_f)
		# Applied near the centre of mass height so the car leans but never trips itself.
		var at: Vector3 = h.position + up * (com - h.position).dot(up) * 0.85
		apply_force(side * lat_f, at - global_position)
		apply_force(fwd * _drive_force(speed) * 0.25, at - global_position)

	if grounded == 0:
		_air_control(dt)
	elif not in_loop:
		apply_central_force(-ground_normal * abs_speed * 60.0)

	var flat := linear_velocity.slide(ground_normal)
	slip = 0.0
	if grounded >= 3 and flat.length() > 8.0:
		slip = absf((-global_basis.z).signed_angle_to(flat, ground_normal))
		if slip > PI / 2:
			slip = PI - slip

	_flip_time = _flip_time + dt if up.y < 0.25 and linear_velocity.length() < 3.0 and not in_loop else 0.0
	if _flip_time > 1.6:
		_flip_time = 0.0
		recover()
	_safe_timer += dt
	if _safe_timer > 1.0 and grounded == 4 and up.y > 0.95 and global_position.x < 125.0 and not in_loop:
		_safe_timer = 0.0
		var f := (-global_basis.z).slide(Vector3.UP).normalized()
		_safe = Transform3D(Basis.looking_at(f), global_position + Vector3.UP * 0.6)
	_effects()

func _drive_force(speed: float) -> float:
	var f := 0.0
	var top: float = stats.top_speed
	if throttle > 0.0:
		f = stats.accel * throttle * clampf(1.0 - speed / top, 0.0, 1.0) * 1.35
		if speed < -1.0:
			f = 22.0
	elif throttle < 0.0:
		f = 22.0 * throttle if speed > 1.0 else 7.0 * throttle * clampf(1.0 + speed / 12.0, 0.0, 1.0)
	else:
		f = -clampf(speed, -1.0, 1.0) * 1.6
	if boosting and speed < stats.boost_top:
		f += stats.boost_accel
	elif speed > top:
		f -= 3.0
	if handbrake:
		f -= clampf(speed, -1.0, 1.0) * 5.0
	return f * mass

func _air_control(dt: float) -> void:
	var roll := Input.get_axis("roll_left", "roll_right")
	var pitch := throttle
	var yaw := steer
	if not bot.is_empty():
		roll = bot.get("roll", 0.0)
		pitch = bot.get("pitch", 0.0)
	var c: float = stats.air_control
	var target := global_basis * Vector3(-pitch * 4.6 * c, yaw * 2.6 * c, -roll * 5.6 * c)
	var active := absf(pitch) + absf(yaw) + absf(roll) > 0.1
	angular_velocity = angular_velocity.lerp(target, clampf(dt * (4.5 if active else 2.4), 0.0, 1.0))
	if not active and global_basis.y.y > 0.5:
		# Gentle nose-to-velocity levelling for clean landings.
		var tilt := global_basis.y.cross(Vector3.UP)
		angular_velocity += tilt * dt * 3.0
	if boosting:
		apply_central_force(-global_basis.z * mass * stats.boost_accel * 0.55)

func _find_loop() -> Node3D:
	for l: Node3D in get_tree().get_nodes_in_group("loops"):
		if l.contains(global_position, linear_velocity.length(), in_loop == l):
			return l
	return null

func _loop_assist(dt: float) -> void:
	var dir := in_loop.guide(global_position, linear_velocity) as Vector3
	var up := global_basis.y
	var f := (-global_basis.z).slide(up).normalized()
	dir = dir.slide(up).normalized()
	var err := f.signed_angle_to(dir, up)
	var yaw_rate := angular_velocity.dot(up)
	angular_velocity += up * (clampf(err * 9.0, -2.5, 2.5) - yaw_rate) * clampf(dt * 14.0, 0.0, 1.0)

func _detect_crash(dt: float) -> void:
	_grace = maxf(0.0, _grace - dt)
	var dv := linear_velocity - _prev_vel
	dv.y = 0.0
	if _grace <= 0.0 and dv.length() > 13.0 and not in_loop:
		_grace = 0.6
		crashed.emit(dv.length())
	_prev_vel = linear_velocity

# --- looks -------------------------------------------------------------------

func _build_visual() -> void:
	_paint = Kit.mat(PAINTS[0], 0.42, 0.25).duplicate()
	var paint := _paint
	set_paint(paint_id)
	var primer := Kit.mat(Color("8d8178"), 0.9)
	var rust := Kit.mat(Color("7a3d22"), 0.95)
	var glass := Kit.mat(Color("0d1420"), 0.08, 0.6)
	var chrome := Kit.mat(Color("b9bec8"), 0.25, 0.9)
	var dark := Kit.mat(Color("15151a"), 0.8)
	var lower := PackedVector2Array([
		Vector2(-1.95, -0.1), Vector2(-2.12, 0.05), Vector2(-2.1, 0.34), Vector2(-1.95, 0.44), Vector2(-0.75, 0.54),
		Vector2(1.2, 0.56), Vector2(2.02, 0.52), Vector2(2.12, 0.4), Vector2(2.12, 0.05), Vector2(1.95, -0.1)])
	_add_mesh(Kit.prism(lower, 1.74, 0.94), paint)
	_add_mesh(Kit.prism(PackedVector2Array([Vector2(-0.95, 0.5), Vector2(-0.25, 0.98), Vector2(0.95, 0.99), Vector2(1.45, 0.52)]), 1.56, 0.76), glass)
	_add_mesh(Kit.prism(PackedVector2Array([Vector2(-0.3, 0.97), Vector2(-0.2, 1.03), Vector2(0.9, 1.04), Vector2(1.02, 0.97)]), 1.22, 0.94), paint)
	# mismatched hood, one dodgy door, rust along the sills
	var hood := Kit.box(self, Vector3(1.36, 0.03, 1.0), Vector3(0, 0.505, -1.36), primer)
	hood.rotation.x = deg_to_rad(4.8)
	_shabby.append(hood)
	_shabby.append(Kit.box(self, Vector3(0.03, 0.4, 0.95), Vector3(0.855, 0.24, 0.05), primer))
	for s: float in [-1.0, 1.0]:
		_shabby.append(Kit.box(self, Vector3(0.05, 0.1, 1.9), Vector3(s * 0.86, -0.05, 0), rust))
		Kit.box(self, Vector3(0.05, 0.05, 0.05), Vector3(s * 0.8, 0.62, -0.62), dark)
		Kit.box(self, Vector3(0.22, 0.14, 0.12), Vector3(s * 0.93, 0.66, -0.6), paint)
		for z: float in [-1.32, 1.28]:
			var arch := Kit.cyl(self, 0.45, 0.45, 0.04, Vector3(s * 0.85, 0.0, z), dark, 20)
			arch.rotation.z = PI / 2
		Kit.box(self, Vector3(0.4, 0.15, 0.05), Vector3(s * 0.56, 0.24, -2.11), Kit.neon(Color("fff0c8"), 4.0))
		var lamp := SpotLight3D.new()
		lamp.position = Vector3(s * 0.56, 0.3, -2.15)
		lamp.rotation.x = deg_to_rad(-5)
		lamp.light_color = Color("ffe9bd")
		lamp.light_energy = 5.0
		lamp.spot_range = 38.0
		lamp.spot_angle = 30.0
		add_child(lamp)
	Kit.box(self, Vector3(1.82, 0.14, 0.16), Vector3(0, 0.03, -2.14), chrome)
	Kit.box(self, Vector3(1.82, 0.14, 0.16), Vector3(0, 0.03, 2.14), chrome)
	Kit.box(self, Vector3(0.6, 0.12, 0.04), Vector3(0, 0.25, -2.12), dark)
	_brake_mat = Kit.neon(Color("ff1d3c"), 2.0).duplicate()
	Kit.box(self, Vector3(0.5, 0.13, 0.04), Vector3(-0.55, 0.3, 2.13), _brake_mat)
	Kit.box(self, Vector3(0.5, 0.13, 0.04), Vector3(0.55, 0.3, 2.13), _brake_mat)
	for i in 4:
		var hub := Node3D.new()
		var tyre := Kit.cyl(hub, RADIUS, RADIUS, 0.26, Vector3.ZERO, dark, 24)
		tyre.rotation.z = PI / 2
		var rim := Kit.cyl(hub, 0.2, 0.2, 0.275, Vector3.ZERO, chrome if i != 1 else rust, 6)
		rim.rotation.z = PI / 2
		add_child(hub)
		_wheels.append(hub)
	for s: float in [-0.45, 0.45]:
		_flames.append(_particles(Vector3(s, 0.05, 2.25), Color("39e6ff"), 0.22, 0.25, 9.0))
	for s: float in [-0.86, 0.86]:
		_smoke.append(_particles(Vector3(s, -0.4, 1.4), Color(0.95, 0.8, 0.95, 0.22), 0.9, 0.9, 1.5, false))

func set_paint(id: int) -> void:
	paint_id = id
	if _paint:
		_paint.albedo_color = PAINTS[id]

## Recomputes stats and bolts visible parts on for whatever has been bought.
func apply_levels() -> void:
	stats = Up.stats(levels)
	if _wheels.is_empty():
		return      # not built yet; _ready calls this again
	if _mods:
		_mods.queue_free()
	_mods = Node3D.new()
	add_child(_mods)
	var steel := Kit.mat(Color("c3c8d6"), 0.25, 0.9)
	var dark := Kit.mat(Color("15151a"), 0.6, 0.3)
	var cyan := Kit.neon(Color("25e2ff"), 3.0)
	var pink := Kit.neon(Color("ff2fa0"), 3.0)
	var total := 0
	for k: String in levels:
		total += int(levels[k])
	for n in _shabby:
		n.visible = total < 5
	if levels.engine > 0:
		var h: float = 0.1 + levels.engine * 0.035
		Kit.box(_mods, Vector3(0.62, h, 0.7), Vector3(0, 0.5 + h * 0.5, -1.3), dark)
		Kit.box(_mods, Vector3(0.5, h * 0.5, 0.04), Vector3(0, 0.5 + h * 0.55, -1.66), pink)
	if levels.nitro > 0:
		for s: float in [-0.45, 0.45]:
			var r: float = 0.07 + levels.nitro * 0.014
			var pipe := Kit.cyl(_mods, r, r, 0.4, Vector3(s, 0.03, 2.2), steel, 14)
			pipe.rotation.x = PI / 2
			var core := Kit.cyl(_mods, r * 0.7, r * 0.7, 0.42, Vector3(s, 0.03, 2.2), cyan, 14)
			core.rotation.x = PI / 2
	if levels.air > 0:
		var y: float = 0.72 + levels.air * 0.05
		for s: float in [-0.6, 0.6]:
			Kit.box(_mods, Vector3(0.05, y - 0.5, 0.2), Vector3(s, (y + 0.5) * 0.5, 1.9), dark)
		Kit.box(_mods, Vector3(1.8, 0.05, 0.42), Vector3(0, y, 1.92), dark)
		Kit.box(_mods, Vector3(1.8, 0.03, 0.04), Vector3(0, y, 2.14), pink)
	if levels.ram > 0:
		var n: int = levels.ram
		Kit.box(_mods, Vector3(1.9, 0.16 + n * 0.04, 0.1), Vector3(0, 0.12, -2.3), steel)
		for i in n + 1:
			var x := lerpf(-0.8, 0.8, i / float(n))
			var spike := Kit.cyl(_mods, 0.0, 0.08, 0.32, Vector3(x, 0.12, -2.5), steel, 8)
			spike.rotation.x = -PI / 2
	if levels.hop > 0:
		for s: float in [-0.78, 0.78]:
			Kit.box(_mods, Vector3(0.06, 0.05, 1.7), Vector3(s, -0.16, 0), cyan)
		var glow := OmniLight3D.new()
		glow.position.y = -0.25
		glow.light_color = Color("25e2ff")
		glow.light_energy = 0.8 + levels.hop * 0.4
		glow.omni_range = 3.2
		_mods.add_child(glow)
	for i in 4:
		var old := _wheels[i].get_node_or_null("NeonRim")
		if old:
			old.free()
		if levels.tyres > 0:
			var rim := Kit.cyl(_wheels[i], 0.12 + levels.tyres * 0.02, 0.12 + levels.tyres * 0.02, 0.29, Vector3.ZERO, pink, 6)
			rim.name = "NeonRim"
			rim.rotation.z = PI / 2

func _add_mesh(mesh: Mesh, material: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	add_child(mi)

func _particles(pos: Vector3, color: Color, size: float, life: float, speed: float, glow := true) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 40
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	p.position = pos
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.1, 1)
	pm.spread = 12.0
	pm.initial_velocity_min = speed * 0.6
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, 0.6, 0)
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4 if not glow else 1.0))
	curve.add_point(Vector2(1, 1.6 if not glow else 0.0))
	curve.max_value = 2.0
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var g := Gradient.new()
	g.set_color(0, color)
	g.set_color(1, Color(color, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var sm := SphereMesh.new()
	sm.radius = size * 0.5
	sm.height = size
	sm.radial_segments = 8
	sm.rings = 4
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if glow:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(3, 3, 3)
	sm.material = m
	p.draw_pass_1 = sm
	add_child(p)
	return p

func _animate_wheel(i: int, drop: float, steer_angle: float) -> void:
	if i == 0:
		_spin = fmod(_spin - forward_speed() / RADIUS * get_physics_process_delta_time(), TAU)
	_wheels[i].position = MOUNTS[i] - Vector3(0, drop, 0)
	_wheels[i].rotation = Vector3(_spin, steer_angle if i < 2 else 0.0, 0)

func _effects() -> void:
	for f in _flames:
		f.emitting = boosting
	var drifting := grounded >= 3 and slip > 0.25
	for s in _smoke:
		s.emitting = drifting
	_brake_mat.emission_energy_multiplier = 7.0 if throttle < 0.0 or handbrake else 1.6
