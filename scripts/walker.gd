extends CharacterBody3D
## The driver on foot. W/S walk, A/D turn, Shift run, Space jump.
## Dresses, walks and panics like any pedestrian, so the other player has to guess.

const Npc = preload("res://scripts/npc.gd")
const Ragdoll = preload("res://scripts/ragdoll.gd")
const STROLL := 1.7      # the pace the crowd walks at
const RUN := 6.5
var outfit_id := randi() % 10000
var look := {}
var panic := 0.0
var net: Node
var _flee := Vector3.ZERO
var down := false        # flattened by a car
var body: Node3D
var _down_t := 0.0
var cam: Camera3D
var parts := {}
var bot := {}
var frozen := false      # a menu is open
var _phase := 0.0

func _ready() -> void:
	collision_layer = 8
	collision_mask = 1 | 2
	var cs := CollisionShape3D.new()
	var c := CapsuleShape3D.new()
	c.radius = 0.3
	c.height = 1.8
	cs.shape = c
	cs.position.y = 0.92
	add_child(cs)
	look = Npc.outfit(outfit_id)
	parts = Npc.build_parts(self, look)

func knock(car_vel: Vector3) -> void:
	if down:
		return
	down = true
	panic = 0.0
	_down_t = 0.0
	body = Ragdoll.new()
	get_parent().add_child(body)
	body.setup(global_transform.orthonormalized(), parts, look, car_vel)
	collision_layer = 0
	_show(false)

func stand() -> void:
	if not down:
		return
	down = false
	if is_instance_valid(body):
		body.queue_free()
	body = null
	velocity = Vector3.ZERO
	collision_layer = 8
	_show(true)
	reset_physics_interpolation()

func torso_velocity() -> Vector3:
	return body.bodies.torso.linear_velocity if down and is_instance_valid(body) else velocity

func _show(on: bool) -> void:
	for p: Node3D in parts.values():
		p.visible = on

func _lie(dt: float) -> void:
	_down_t += dt
	if not is_instance_valid(body):
		stand()
		return
	var torso: RigidBody3D = body.bodies.torso
	global_position = torso.global_position + Vector3.DOWN * 0.15
	if _down_t > 7.0 or (_down_t > 2.2 and torso.linear_velocity.length() < 0.8):
		stand()

## Same nerves as the crowd: see npc.gd.
func alarm(threat: Vector3, threat_vel: Vector3, honk: bool) -> void:
	var away := global_position - threat
	away.y = 0.0
	if not Npc.scared(away, threat_vel, honk):
		return
	if panic <= 0.0:
		_flee = Vector3(clampf(away.x, -1.0, 1.0) * 0.35, 0, signf(away.z) if away.z != 0.0 else 1.0).normalized()
		_phase += randf()
	panic = randf_range(2.0, 3.5)

func _physics_process(dt: float) -> void:
	panic = maxf(0.0, panic - dt)
	if net and net.connected and net.rival_mode() == net.IN_CAR:
		alarm(net.rival_car.global_position, net.rival_velocity(), net.rival_flags() & 4 != 0)
	if down:
		_lie(dt)
		return
	var turn := Input.get_axis("steer_right", "steer_left")
	var go := Input.get_axis("brake", "accelerate")
	if frozen:
		turn = 0.0
		go = 0.0
	if not bot.is_empty():
		turn = bot.get("turn", 0.0)
		go = bot.get("go", 0.0)
	rotation.y += turn * dt * 2.8
	var running := go > 0.0 and Input.is_action_pressed("boost") and not frozen
	var want := -global_basis.z * go * (RUN if running else STROLL)
	if panic > 0.0:
		if absf(go) + absf(turn) < 0.1:
			# hands off the keys: bolt like everyone else would
			rotation.y = lerp_angle(rotation.y, atan2(-_flee.x, -_flee.z), dt * 9.0)
			want = _flee * 5.0
		else:
			want = -global_basis.z * go * maxf(5.0, RUN if running else 0.0)
	velocity.x = lerpf(velocity.x, want.x, dt * 10.0)
	velocity.z = lerpf(velocity.z, want.z, dt * 10.0)
	velocity.y -= 16.5 * dt
	if is_on_floor() and not frozen and Input.is_action_just_pressed("handbrake"):
		velocity.y = 6.0
	move_and_slide()
	var pace := Vector2(velocity.x, velocity.z).length()
	# nobody in this town runs without waving their arms
	var wild_now := wild()
	_phase += dt * (15.0 if wild_now else 7.0) * clampf(pace / STROLL, 0.0, 1.0)
	Npc.pose(parts, _phase, (1.0 if wild_now else 0.55) * clampf(pace / STROLL, 0.0, 1.0), wild_now)

func wild() -> bool:
	return panic > 0.0 or Vector2(velocity.x, velocity.z).length() > 4.0

func _process(dt: float) -> void:
	var xf := get_global_transform_interpolated()
	var focus := xf.origin + Vector3.UP * 1.6
	var pos := focus + xf.basis.z * 4.2 + Vector3.UP * 0.9
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(focus, pos, 1))
	if hit:
		pos = hit.position + hit.normal * 0.2
	cam.global_position = cam.global_position.lerp(pos, 1.0 - exp(-dt * 9.0))
	cam.look_at(focus - xf.basis.z * 2.0)
	cam.fov = lerpf(cam.fov, 65.0, dt * 4.0)
