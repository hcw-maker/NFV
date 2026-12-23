extends CharacterBody3D
## The driver on foot. W/S walk, A/D turn, Shift run, Space jump.

const Npc = preload("res://scripts/npc.gd")
var cam: Camera3D
var parts := {}
var bot := {}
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
	parts = Npc.build_parts(self, {"skin": Color("c98d62"), "shirt": Color("ff2fa0"), "pants": Color("1d1836"), "hair": Color("2a1a14")})

func _physics_process(dt: float) -> void:
	var turn := Input.get_axis("steer_right", "steer_left")
	var go := Input.get_axis("brake", "accelerate")
	if not bot.is_empty():
		turn = bot.get("turn", 0.0)
		go = bot.get("go", 0.0)
	rotation.y += turn * dt * 2.8
	var speed := 7.5 if Input.is_action_pressed("boost") else 3.6
	var want := -global_basis.z * go * speed
	velocity.x = lerpf(velocity.x, want.x, dt * 10.0)
	velocity.z = lerpf(velocity.z, want.z, dt * 10.0)
	velocity.y -= 16.5 * dt
	if is_on_floor() and Input.is_action_just_pressed("handbrake"):
		velocity.y = 6.0
	move_and_slide()
	var pace := Vector2(velocity.x, velocity.z).length()
	_phase += dt * pace * 2.6
	var s := sin(_phase) * clampf(pace / 5.0, 0.0, 1.0)
	parts.leg_l.rotation.x = s
	parts.leg_r.rotation.x = -s
	parts.arm_l.rotation.x = -s
	parts.arm_r.rotation.x = s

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
