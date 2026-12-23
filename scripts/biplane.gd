extends Node3D
## Biplane model plus an analytic flight model (no rigid body, so it is cheap and predictable).
## Controls: pitch + is nose up, roll + is right, yaw + is right.

const Kit = preload("res://scripts/kit.gd")
const STALL := 21.0
const GROUND_CLEAR := 1.55

var enemy := false
var ace := false
var hp := 100.0
var max_hp := 100.0
var speed := 0.0
var throttle := 0.0
var pitch := 0.0
var roll := 0.0
var yaw := 0.0
var landed := false
var falling := false      # shot down, going in
var crashed := false
var stalled := false
var firing := false
var heat := 0.0
var jammed := 0.0
var velocity := Vector3.ZERO
# things that break (only the player suffers these)
const FULL_AMMO := 500
var ammo := FULL_AMMO
var engine := 1.0        # 1 healthy .. 0 seized
var fuel := 1.0
var leak := 0.0          # fuel lost per second
var cables := 1.0        # control authority
var wounds := 0
var blood := 1.0
var jam_left := 0        # hammer blows still needed
var _cough := 0.0
var _holes: Array[Node3D] = []
var _rates := Vector3.ZERO
var _sink := 0.0
var _prop: Node3D
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _muzzle: Node3D
var _spin_dir := 1.0

func _ready() -> void:
	_build()

## The other player's machine: posed from network state instead of flown.
func puppet_step(xf: Transform3D, vel: Vector3, flags: int, dt: float) -> void:
	velocity = vel
	falling = flags & 2 != 0
	visible = flags & 4 == 0
	if position.distance_to(xf.origin) > 60.0:
		transform = xf
		reset_physics_interpolation()
	else:
		transform = transform.interpolate_with(xf, minf(1.0, dt * 16.0)).orthonormalized()
	_prop.rotation.z += dt * 40.0
	_smoke.emitting = visible and flags & 10 != 0
	_fire.emitting = visible and falling

func repair() -> void:
	hp = max_hp
	ammo = FULL_AMMO
	engine = 1.0
	fuel = 1.0
	leak = 0.0
	cables = 1.0
	wounds = 0
	blood = 1.0
	jam_left = 0
	jammed = 0.0
	heat = 0.0
	for h in _holes:
		h.queue_free()
	_holes.clear()

func running() -> bool:
	return fuel > 0.0 and engine > 0.05

## Engine output 0..1, coughing as it dies.
func power_out(dt: float) -> float:
	fuel = maxf(0.0, fuel - (throttle * 0.0011 + leak) * dt)
	blood = maxf(0.0, blood - wounds * 0.011 * dt)
	if not running():
		return 0.0
	if engine < 0.8 or fuel < 0.06:
		_cough -= dt
		if _cough < -0.25:
			_cough = randf_range(0.25, 1.6) * maxf(engine, 0.25)
		if _cough < 0.0:
			return 0.1
	return 0.35 + 0.65 * engine

func pock() -> void:
	if _holes.size() > 60:
		return
	var at := Vector3(randf_range(-4.2, 4.2), [1.105, -0.44].pick_random(), randf_range(-1.2, -0.1))
	if randf() < 0.35:
		at = Vector3([-0.4, 0.4].pick_random(), randf_range(0.0, 0.4), randf_range(0.8, 3.0))
	_holes.append(Kit.box(self, Vector3(randf_range(0.07, 0.2), 0.03, randf_range(0.07, 0.24)), at, Kit.mat(Color("0c0a08"), 1.0)))

func step(dt: float, ground: float) -> void:
	_prop.rotation.z += dt * (6.0 + throttle * 40.0)
	jammed = maxf(0.0, jammed - dt)
	heat = maxf(0.0, heat - dt * (0.12 if firing else 0.35))
	if falling:
		_fall(dt)
	elif landed:
		_taxi(dt, ground)
	else:
		_fly(dt)
	position += velocity * dt
	var clear := position.y - ground
	if clear < GROUND_CLEAR and not landed:
		var soft := not falling and velocity.y > -7.5 and speed < 38.0 and basis.y.y > 0.86
		if soft:
			landed = true
			_rates = Vector3.ZERO
			var f := -basis.z
			f.y = 0.0
			basis = Basis.looking_at(f.normalized())
			position.y = ground + GROUND_CLEAR
		else:
			crashed = true
			position.y = ground + 0.5
	_smoke.emitting = (hp < max_hp * 0.55 or engine < 0.7) and not crashed
	_fire.emitting = (falling or hp < max_hp * 0.2) and not crashed

func _fly(dt: float) -> void:
	var fwd := -basis.z
	var auth := clampf(speed / 32.0, 0.1, 1.15) * (0.75 + 0.25 * hp / max_hp) * cables
	var nimble := 1.15 if ace else 1.0
	var want := Vector3(pitch * 1.15, -yaw * 0.45, -roll * 2.1) * auth * nimble
	_rates = _rates.lerp(want, clampf(dt * 5.0, 0.0, 1.0))
	basis = basis * Basis.from_euler(_rates * dt)
	# banked wings drag the nose round
	basis = Basis(Vector3.UP, basis.x.y * 0.62 * auth * dt) * basis
	var power := throttle * 11.5 * power_out(dt)
	speed += (power - speed * speed * 0.0042 + -fwd.y * 9.8 - absf(_rates.x) * 2.6) * dt
	speed = clampf(speed, 4.0, 95.0)
	stalled = speed < STALL
	_sink = lerpf(_sink, clampf((STALL + 3.0 - speed) / 10.0, 0.0, 1.0) * 14.0, dt * 2.0)
	if stalled:
		# the nose falls through and the wings go sloppy
		var axis := (-basis.z).cross(Vector3.DOWN)
		if axis.length() > 0.05:
			basis = Basis(axis.normalized(), dt * 0.9) * basis
	basis = basis.orthonormalized()
	velocity = -basis.z * speed + Vector3.DOWN * _sink

func _taxi(dt: float, ground: float) -> void:
	var grip := 4.5 if throttle < 0.1 else 0.6
	speed = maxf(0.0, speed + (throttle * 9.0 * power_out(dt) - speed * speed * 0.004 - grip) * dt)
	basis = Basis(Vector3.UP, -clampf(yaw + roll, -1.0, 1.0) * 0.8 * clampf(speed / 8.0, 0.0, 1.0) * dt) * basis
	velocity = -basis.z * speed
	position.y = ground + GROUND_CLEAR
	if speed > 25.0 and pitch > 0.1:
		landed = false
		_sink = 0.0
		basis = basis * Basis(Vector3.RIGHT, 0.09)
		position.y += 0.25

func _fall(dt: float) -> void:
	throttle = 0.0
	_rates = _rates.lerp(Vector3(-0.25, 0.4 * _spin_dir, 3.2 * _spin_dir), dt * 1.5)
	basis = (basis * Basis.from_euler(_rates * dt)).orthonormalized()
	var axis := (-basis.z).cross(Vector3.DOWN)
	if axis.length() > 0.05:
		basis = (Basis(axis.normalized(), dt * 0.55) * basis).orthonormalized()
	speed = minf(speed + 7.0 * dt, 80.0)
	velocity = velocity.lerp(-basis.z * speed + Vector3.DOWN * 8.0, dt * 2.0)

func hurt(amount: float) -> bool:
	if falling or crashed:
		return false
	hp -= amount
	if hp <= 0.0:
		hp = 0.0
		falling = true
		_spin_dir = [-1.0, 1.0].pick_random()
		return true
	return false

## Returns true on ticks where the twin guns actually fire.
func try_fire() -> bool:
	if jammed > 0.0 or jam_left > 0 or ammo <= 0 or falling or landed:
		return false
	heat += 0.035
	if heat > 1.0:
		heat = 0.4
		if enemy:
			jammed = 2.8
		else:
			jam_left = randi_range(4, 7)
		return false
	if not enemy:
		ammo -= 1
	return true

func muzzle() -> Vector3:
	return global_transform * Vector3(0, 0.55, -2.4)

func flash(on: bool) -> void:
	_muzzle.visible = on
	_muzzle.rotation.z = randf() * TAU

# --- looks -------------------------------------------------------------------

func _build() -> void:
	var cloth := Color("7d7350") if not enemy else (Color("1b1a1c") if ace else Color("7a2a22"))
	var fabric := Kit.mat(cloth, 0.95)
	var under := Kit.mat(cloth.lightened(0.18), 0.95)
	var wood := Kit.mat(Color("5a3d25"), 0.8)
	var iron := Kit.mat(Color("2b2b2e"), 0.45, 0.7)
	var pale := Kit.mat(Color("cfc6ad"), 0.95)
	var body := MeshInstance3D.new()
	body.mesh = Kit.prism(PackedVector2Array([Vector2(-1.9, -0.45), Vector2(-1.95, 0.35), Vector2(-0.4, 0.5), Vector2(0.9, 0.42), Vector2(4.0, 0.16), Vector2(4.0, -0.05), Vector2(0.6, -0.52)]), 0.92, 0.85)
	body.material_override = fabric
	add_child(body)
	var cowl := Kit.cyl(self, 0.56, 0.62, 0.7, Vector3(0, -0.03, -2.0), iron, 18)
	cowl.rotation.x = PI / 2
	for side: Array in [[1.05, 9.0, 0.1], [-0.5, 8.2, 0.25]]:
		Kit.box(self, Vector3(side[1], 0.09, 1.35), Vector3(0, side[0], -0.75 + side[2]), fabric)
		Kit.box(self, Vector3(side[1] - 0.3, 0.03, 1.15), Vector3(0, side[0] - 0.06, -0.75 + side[2]), under)
		for i in 9:
			Kit.box(self, Vector3(0.03, 0.02, 1.3), Vector3(lerpf(-0.47, 0.47, i / 8.0) * side[1], side[0] + 0.05, -0.75 + side[2]), under)
	for x: float in [-3.3, -1.7, 1.7, 3.3]:
		for z: float in [-1.15, -0.25]:
			Kit.box(self, Vector3(0.06, 1.55, 0.09), Vector3(x, 0.27, z), wood)
	for x: float in [-0.38, 0.38]:
		Kit.box(self, Vector3(0.05, 0.62, 0.07), Vector3(x, 0.74, -1.1), wood)
		Kit.box(self, Vector3(0.05, 0.62, 0.07), Vector3(x, 0.74, -0.3), wood)
	for s: float in [-1.0, 1.0]:
		for flip: float in [-1.0, 1.0]:
			var wire := Kit.box(self, Vector3(2.25, 0.015, 0.015), Vector3(s * 2.5, 0.27, -0.7), iron)
			wire.rotation.z = flip * 0.76
		# plain bar markings on the wings, not any real insignia
		Kit.box(self, Vector3(0.3, 0.02, 1.2), Vector3(s * 3.75, 1.11, -0.65), pale)
		if not enemy:
			Kit.box(self, Vector3(0.18, 0.02, 1.2), Vector3(s * 3.4, 1.11, -0.65), Kit.mat(Color("3d5a78"), 0.9))
		var gun := Kit.cyl(self, 0.045, 0.045, 1.3, Vector3(s * 0.17, 0.56, -1.4), iron, 8)
		gun.rotation.x = PI / 2
		var leg := Kit.box(self, Vector3(0.06, 0.95, 0.08), Vector3(s * 0.6, -0.85, -1.1), wood)
		leg.rotation.z = s * 0.35
		var wheel := Kit.cyl(self, 0.38, 0.38, 0.12, Vector3(s * 0.85, -1.17, -1.1), Kit.mat(Color("22201e"), 0.9), 16)
		wheel.rotation.z = PI / 2
	Kit.box(self, Vector3(1.7, 0.05, 0.05), Vector3(0, -1.17, -1.1), wood)
	Kit.box(self, Vector3(2.9, 0.06, 0.85), Vector3(0, 0.12, 3.6), fabric)
	Kit.box(self, Vector3(0.06, 1.0, 0.85), Vector3(0, 0.6, 3.75), pale)
	# pilot: leather cap, goggles, scarf
	Kit.box(self, Vector3(0.42, 0.3, 0.3), Vector3(0, 0.5, 0.45), Kit.mat(Color("4a3322"), 0.8))
	Kit.box(self, Vector3(0.25, 0.27, 0.27), Vector3(0, 0.78, 0.42), Kit.mat(Color("5e4029"), 0.7))
	Kit.box(self, Vector3(0.24, 0.08, 0.05), Vector3(0, 0.8, 0.28), Kit.mat(Color("b9a25a"), 0.2, 0.6))
	Kit.box(self, Vector3(0.12, 0.05, 0.7), Vector3(0.1, 0.64, 0.85), pale)
	Kit.box(self, Vector3(0.5, 0.2, 0.03), Vector3(0, 0.64, -0.12), _see_through(Color(0.6, 0.68, 0.7, 0.16)))
	_prop = Node3D.new()
	_prop.position = Vector3(0, -0.03, -2.42)
	add_child(_prop)
	Kit.box(_prop, Vector3(0.18, 2.5, 0.06), Vector3.ZERO, wood)
	var disc := Kit.cyl(_prop, 1.28, 1.28, 0.01, Vector3.ZERO, _see_through(Color(0.12, 0.1, 0.08, 0.16)), 24)
	disc.rotation.x = PI / 2
	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0, 0.56, -2.15)
	_muzzle.visible = false
	add_child(_muzzle)
	for s: float in [-0.17, 0.17]:
		Kit.box(_muzzle, Vector3(0.2, 0.2, 0.5), Vector3(s, 0, 0), Kit.neon(Color("ffc566"), 7.0))
	_smoke = puff(self, Vector3(0, 0.1, -1.0), Color(0.08, 0.07, 0.07, 0.55), 70, 3.2, 1.0, 5.0)
	_fire = puff(self, Vector3(0, 0.1, -1.4), Color(1.0, 0.45, 0.1, 0.8), 50, 0.7, 1.1, 0.5, true)

static func _see_through(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m

static var _soft: GradientTexture2D
static func soft_texture() -> GradientTexture2D:
	if _soft == null:
		var g := Gradient.new()
		g.set_color(0, Color.WHITE)
		g.set_color(1, Color(1, 1, 1, 0))
		_soft = GradientTexture2D.new()
		_soft.gradient = g
		_soft.fill = GradientTexture2D.FILL_RADIAL
		_soft.fill_from = Vector2(0.5, 0.5)
		_soft.fill_to = Vector2(1.0, 0.5)
	return _soft

## Soft billboard particle emitter shared by smoke, fire and dirt.
static func puff(parent: Node3D, pos: Vector3, c: Color, amount: int, life: float, s0: float, s1: float, glow := false) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emitting = false
	p.position = pos
	p.visibility_aabb = AABB(Vector3(-150, -150, -150), Vector3(300, 300, 300))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 40.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 2.5
	pm.gravity = Vector3(1.0, 1.2, 0)
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	var curve := Curve.new()
	curve.max_value = maxf(s0, s1)
	curve.add_point(Vector2(0, s0))
	curve.add_point(Vector2(1, s1))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var g := Gradient.new()
	g.set_color(0, c)
	g.set_color(1, Color(c.darkened(0.5) if glow else c, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new()
	var m := StandardMaterial3D.new()
	m.albedo_texture = soft_texture()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	if glow:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(2.5, 2.5, 2.5)
	q.material = m
	p.draw_pass_1 = q
	parent.add_child(p)
	return p
