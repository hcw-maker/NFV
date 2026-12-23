extends Node3D
## Keeps a population of pedestrians around the car and detects hits.

signal bonked(position: Vector3, speed: float)
const Npc = preload("res://scripts/npc.gd")
const COUNT := 90
const MAX_RAGDOLLS := 18
var car: RigidBody3D
var npcs: Array[Node3D] = []
var ragdolls: Array[Node3D] = []

func _ready() -> void:
	for i in COUNT:
		_spawn(12.0)

func _spawn(min_dist: float) -> void:
	var lines: Array[float] = [50.0, 70.5, 74.5, 110.0, 122.0, 140.0, -11.0, -29.0, -91.0, -109.0, -171.0, -189.0, -251.0, -269.0]
	var pos := Vector3.ZERO
	for attempt in 12:
		var x: float = lines.pick_random() + randf_range(-1.0, 1.0)
		pos = Vector3(x, 0.05, clampf(car.global_position.z + randf_range(-150, 150), -400, 400))
		var d := pos.distance_to(car.global_position)
		var yard := pos.x < -25.0 and pos.x > -175.0 and pos.z > 105.0 and pos.z < 295.0
		if d > min_dist and d < 175.0 and not yard:
			break
	var n := Npc.new()
	n.position = pos
	n.line_x = pos.x
	n.dir = Vector3(0, 0, [-1.0, 1.0].pick_random())
	n.speed = randf_range(0.9, 1.9)
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(n)
	npcs.append(n)

func spawn_at(pos: Vector3) -> void:
	_spawn(12.0)
	npcs[-1].global_position = pos
	npcs[-1].line_x = pos.x
	npcs[-1].speed = 0.0

func _physics_process(dt: float) -> void:
	var honk := Input.is_action_just_pressed("honk")
	var inv := car.global_transform.affine_inverse()
	var v := car.linear_velocity
	for i in range(npcs.size() - 1, -1, -1):
		var n := npcs[i]
		n.tick(dt, car.global_position, v, honk)
		var p := inv * (n.global_position + Vector3.UP * 0.7)
		if absf(p.x) < 1.35 and absf(p.z) < 2.5 and p.y > -1.4 and p.y < 1.8 and v.length() > 4.5:
			ragdolls.append(n.ragdoll(v * (1.0 + (car.stats.ram - 1.0) * 0.25)))
			bonked.emit(n.global_position, v.length())
			_remove(i)
		elif n.global_position.distance_to(car.global_position) > 190.0 or absf(n.global_position.z) > 415.0:
			_remove(i)
	while npcs.size() < COUNT:
		_spawn(55.0)
	ragdolls = ragdolls.filter(func(r: Variant) -> bool: return is_instance_valid(r))
	if v.length() > 4.0:
		for r in ragdolls:
			var t: Vector3 = inv * r.bodies.torso.global_position
			if absf(t.x) < 1.2 and absf(t.z) < 2.5 and t.y > -1.0 and t.y < 1.5:
				r.punt(v)
	while ragdolls.size() > MAX_RAGDOLLS:
		ragdolls.pop_front().queue_free()

## The shock wave just swept from `r0` to `r1`. Returns how many people it caught.
func blast(at: Vector3, r0: float, r1: float) -> int:
	var hit := 0
	for i in range(npcs.size() - 1, -1, -1):
		var away := npcs[i].global_position - at
		var d := away.length()
		if d < r0 or d >= r1:
			continue
		hit += 1
		# only a few get the full ragdoll at once, or the frame rate pays for it
		if ragdolls.size() < MAX_RAGDOLLS:
			ragdolls.append(npcs[i].ragdoll(away.normalized() * lerpf(38.0, 14.0, d / 190.0) + Vector3.UP * 9.0))
		_remove(i)
	return hit

func _remove(i: int) -> void:
	npcs[i].queue_free()
	npcs.remove_at(i)
